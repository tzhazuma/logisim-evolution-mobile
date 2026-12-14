package com.logisim.evolution.mobile;

/** Directed connection from a component output to an input port. */
public final class Connection {
    public final String from;
    public final String to;
    public final int input;

    public Connection(String from, String to, int input) {
        this.from = from;
        this.to = to;
        this.input = input;
    }
}
