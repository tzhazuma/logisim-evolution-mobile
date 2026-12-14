package com.logisim.evolution.mobile.core;

import java.util.List;
import java.util.Objects;

/**
 * Reversible edit commands for a {@link CircuitDocument}.
 *
 * <p>Every command validates its inputs when it is created, reports success through
 * {@link CircuitCommand#execute()} instead of throwing, and keeps component ids and net
 * connectivity consistent across undo. {@link RemoveComponent} detaches the component's nets on
 * execute and restores them, in order, on undo.
 *
 * <p>Commands are meant to be driven by {@link CircuitHistory}. Their reference to the edited
 * document and to component/net payloads is transient because {@link ComponentNode} evaluators are
 * not serializable; a deserialized command will simply fail to execute instead of corrupting a
 * document.
 */
public final class EditCommands {

    private EditCommands() {
    }

    private static String position(int x, int y) {
        return "(" + x + ", " + y + ")";
    }

    /** Adds a component and records its position. */
    public static final class AddComponent implements CircuitCommand {

        private static final long serialVersionUID = 1L;

        private final transient CircuitDocument document;
        private final transient ComponentNode component;
        private final String componentId;
        private final int x;
        private final int y;

        public AddComponent(CircuitDocument document, ComponentNode component, int x, int y) {
            this.document = Objects.requireNonNull(document, "document must not be null");
            this.component = Objects.requireNonNull(component, "component must not be null");
            this.componentId = component.id();
            this.x = x;
            this.y = y;
        }

        @Override
        public boolean execute() {
            if (document == null || component == null) {
                return false;
            }
            if (document.containsComponent(componentId)) {
                return false;
            }
            try {
                document.addComponent(component, x, y);
                return true;
            } catch (RuntimeException e) {
                return false;
            }
        }

        @Override
        public boolean undo() {
            if (document == null || component == null) {
                return false;
            }
            try {
                return document.removeComponent(componentId) != null;
            } catch (RuntimeException e) {
                return false;
            }
        }

        @Override
        public String description() {
            return "Add component " + componentId + " at " + position(x, y);
        }
    }

    /** Removes a component together with the nets attached to it. */
    public static final class RemoveComponent implements CircuitCommand {

        private static final long serialVersionUID = 1L;

        private final transient CircuitDocument document;
        private final String componentId;

        private transient ComponentNode removedComponent;
        private transient CircuitDocument.Position removedPosition;
        private transient List<Net> removedNets = List.of();

        public RemoveComponent(CircuitDocument document, String componentId) {
            this.document = Objects.requireNonNull(document, "document must not be null");
            if (componentId == null || componentId.isBlank()) {
                throw new IllegalArgumentException("componentId must not be blank");
            }
            this.componentId = componentId;
        }

        @Override
        public boolean execute() {
            if (document == null) {
                return false;
            }
            final var component = document.component(componentId);
            if (component == null) {
                return false;
            }
            final var attached = document.netsFor(componentId);
            final var position = document.position(componentId);
            try {
                for (final var net : attached) {
                    document.removeNet(net.id());
                }
                if (document.removeComponent(componentId) == null) {
                    return false;
                }
            } catch (RuntimeException e) {
                return false;
            }
            removedComponent = component;
            removedPosition = position;
            removedNets = attached;
            return true;
        }

        @Override
        public boolean undo() {
            if (document == null || removedComponent == null) {
                return false;
            }
            if (document.containsComponent(componentId)) {
                return false;
            }
            for (final var net : removedNets) {
                if (document.containsNet(net.id())) {
                    return false;
                }
            }
            final var position = removedPosition == null
                    ? new CircuitDocument.Position(0, 0)
                    : removedPosition;
            try {
                document.addComponent(removedComponent, position.x(), position.y());
                for (final var net : removedNets) {
                    document.addNet(net);
                }
                return true;
            } catch (RuntimeException e) {
                return false;
            }
        }

        @Override
        public String description() {
            return "Remove component " + componentId;
        }
    }

    /** Moves a component to a new canvas position. */
    public static final class MoveComponent implements CircuitCommand {

        private static final long serialVersionUID = 1L;

        private final transient CircuitDocument document;
        private final String componentId;
        private final int x;
        private final int y;

        private transient CircuitDocument.Position previous;

        public MoveComponent(CircuitDocument document, String componentId, int x, int y) {
            this.document = Objects.requireNonNull(document, "document must not be null");
            if (componentId == null || componentId.isBlank()) {
                throw new IllegalArgumentException("componentId must not be blank");
            }
            this.componentId = componentId;
            this.x = x;
            this.y = y;
        }

        @Override
        public boolean execute() {
            if (document == null) {
                return false;
            }
            final var current = document.position(componentId);
            if (!document.moveComponent(componentId, x, y)) {
                return false;
            }
            previous = current;
            return true;
        }

        @Override
        public boolean undo() {
            if (document == null || previous == null) {
                return false;
            }
            return document.moveComponent(componentId, previous.x(), previous.y());
        }

        @Override
        public String description() {
            return "Move component " + componentId + " to " + position(x, y);
        }
    }

    /** Adds a net. */
    public static final class AddNet implements CircuitCommand {

        private static final long serialVersionUID = 1L;

        private final transient CircuitDocument document;
        private final transient Net net;
        private final int netId;

        public AddNet(CircuitDocument document, Net net) {
            this.document = Objects.requireNonNull(document, "document must not be null");
            this.net = Objects.requireNonNull(net, "net must not be null");
            this.netId = net.id();
        }

        @Override
        public boolean execute() {
            if (document == null || net == null) {
                return false;
            }
            if (document.containsNet(netId)) {
                return false;
            }
            try {
                document.addNet(net);
                return true;
            } catch (RuntimeException e) {
                return false;
            }
        }

        @Override
        public boolean undo() {
            if (document == null || net == null) {
                return false;
            }
            return document.removeNet(netId) != null;
        }

        @Override
        public String description() {
            return "Add net " + netId;
        }
    }

    /** Removes a net. */
    public static final class RemoveNet implements CircuitCommand {

        private static final long serialVersionUID = 1L;

        private final transient CircuitDocument document;
        private final int netId;

        private transient Net removedNet;

        public RemoveNet(CircuitDocument document, int netId) {
            this.document = Objects.requireNonNull(document, "document must not be null");
            this.netId = netId;
        }

        @Override
        public boolean execute() {
            if (document == null) {
                return false;
            }
            final var net = document.net(netId);
            if (net == null) {
                return false;
            }
            try {
                if (document.removeNet(netId) == null) {
                    return false;
                }
            } catch (RuntimeException e) {
                return false;
            }
            removedNet = net;
            return true;
        }

        @Override
        public boolean undo() {
            if (document == null || removedNet == null) {
                return false;
            }
            if (document.containsNet(netId)) {
                return false;
            }
            try {
                document.addNet(removedNet);
                return true;
            } catch (RuntimeException e) {
                return false;
            }
        }

        @Override
        public String description() {
            return "Remove net " + netId;
        }
    }
}
