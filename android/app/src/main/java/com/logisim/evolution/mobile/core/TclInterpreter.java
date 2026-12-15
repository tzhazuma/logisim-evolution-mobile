package com.logisim.evolution.mobile.core;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

/**
 * Bounded, deterministic, side-effect-free Tcl subset interpreter for mobile use.
 *
 * <p>Supports word parsing with braces, double quotes, backslash escapes, variable
 * substitution ({@code $name}, {@code ${name}}), command substitution ({@code [...]}),
 * comments, and semicolon/newline command separators. No filesystem, process, network or
 * time-dependent commands exist; unknown or dangerous command names are rejected explicitly.
 * Evaluation is bounded by a command budget, a recursion depth limit and an output limit.
 * Interpreter variables and procedures persist across {@link #eval(String)} calls.
 */
public final class TclInterpreter {

    public static final int DEFAULT_MAX_COMMANDS = 10000;
    public static final int DEFAULT_MAX_RECURSION_DEPTH = 200;
    public static final int DEFAULT_MAX_OUTPUT_CHARS = 1_000_000;

    private static final Set<String> FORBIDDEN_COMMANDS = Set.of(
            "exec", "open", "close", "socket", "source", "load", "unload", "package",
            "file", "glob", "cd", "pwd", "exit", "kill", "pid", "after", "vwait",
            "fconfigure", "flush", "gets", "read", "seek", "tell", "env", "environment",
            "interp", "namespace", "trace", "rename", "unknown", "apply", "uplevel",
            "upvar", "global", "history", "time", "clock", "encoding", "dde", "registry",
            "chan", "oo", "auto_execok", "send", "bind", "update",
            "tclsh", "system", "shell");

    private static final int KIND_TEXT = 0;
    private static final int KIND_VAR = 1;
    private static final int KIND_CMD = 2;

    private static final int STOP_BARE = 0;
    private static final int STOP_QUOTE = 1;
    private static final int STOP_EOF = 2;

    private final int maxCommands;
    private final int maxRecursionDepth;
    private final int maxOutputChars;

    private final Map<String, String> globalVars = new LinkedHashMap<>();
    private final Map<String, ProcDef> procs = new LinkedHashMap<>();
    private final StringBuilder output = new StringBuilder();

    private int commandsExecuted;
    private int budgetSteps;
    private int recursionDepth;

    public TclInterpreter() {
        this(new TclOptions());
    }

    public TclInterpreter(TclOptions options) {
        final TclOptions opts = options == null ? new TclOptions() : options;
        if (opts.maxCommands() < 1) {
            throw new IllegalArgumentException("maxCommands must be >= 1");
        }
        if (opts.maxRecursionDepth() < 1) {
            throw new IllegalArgumentException("maxRecursionDepth must be >= 1");
        }
        if (opts.maxOutputChars() < 1) {
            throw new IllegalArgumentException("maxOutputChars must be >= 1");
        }
        this.maxCommands = opts.maxCommands();
        this.maxRecursionDepth = opts.maxRecursionDepth();
        this.maxOutputChars = opts.maxOutputChars();
    }

    /** Interpreter limits. Defaults: 10000 commands, depth 200, 1M output characters. */
    public static final class TclOptions {
        private int maxCommands = DEFAULT_MAX_COMMANDS;
        private int maxRecursionDepth = DEFAULT_MAX_RECURSION_DEPTH;
        private int maxOutputChars = DEFAULT_MAX_OUTPUT_CHARS;

        public TclOptions setMaxCommands(int value) {
            this.maxCommands = value;
            return this;
        }

        public TclOptions setMaxRecursionDepth(int value) {
            this.maxRecursionDepth = value;
            return this;
        }

        public TclOptions setMaxOutputChars(int value) {
            this.maxOutputChars = value;
            return this;
        }

        public int maxCommands() {
            return maxCommands;
        }

        public int maxRecursionDepth() {
            return maxRecursionDepth;
        }

        public int maxOutputChars() {
            return maxOutputChars;
        }
    }

    /** Result of one {@link #eval(String)} call. */
    public static final class TclResult {
        public final boolean success;
        public final String result;
        public final String output;
        public final String error;
        public final int commandsExecuted;

        public TclResult(boolean success, String result, String output, String error,
                int commandsExecuted) {
            this.success = success;
            this.result = result == null ? "" : result;
            this.output = output == null ? "" : output;
            this.error = error == null ? "" : error;
            this.commandsExecuted = commandsExecuted;
        }

        @Override
        public String toString() {
            return success
                    ? "TclResult{ok, result=" + result + ", commands=" + commandsExecuted + "}"
                    : "TclResult{error=" + error + ", commands=" + commandsExecuted + "}";
        }
    }

    /** Reads a persistent variable from the global scope. */
    public String getVariable(String name) {
        final String value = globalVars.get(name);
        return value == null ? "" : value;
    }

    public boolean hasVariable(String name) {
        return globalVars.containsKey(name);
    }

    public void setVariable(String name, String value) {
        if (name != null && !name.isEmpty()) {
            globalVars.put(name, value == null ? "" : value);
        }
    }

    /** Evaluates a script in the persistent global scope. */
    public TclResult eval(String script) {
        output.setLength(0);
        commandsExecuted = 0;
        budgetSteps = 0;
        recursionDepth = 0;
        final Scope scope = new Scope(globalVars);
        try {
            final String result = executeScript(script == null ? "" : script, 1, scope);
            return new TclResult(true, result, output.toString(), "", commandsExecuted);
        } catch (Signal signal) {
            if ("return".equals(signal.kind)) {
                return new TclResult(true, signal.value, output.toString(), "", commandsExecuted);
            }
            String message;
            if ("break".equals(signal.kind)) {
                message = "invoked \"break\" outside of a loop";
            } else if ("continue".equals(signal.kind)) {
                message = "invoked \"continue\" outside of a loop";
            } else {
                message = signal.value;
            }
            if (signal.line > 0) {
                message = "line " + signal.line + ": " + message;
            }
            return new TclResult(false, "", output.toString(), message, commandsExecuted);
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Internal types

    private static final class Scope {
        final Map<String, String> vars;

        Scope(Map<String, String> vars) {
            this.vars = vars;
        }
    }

    private static final class Signal extends Exception {
        final String kind;
        final String value;
        final int line;

        Signal(String kind, String value, int line) {
            super(value);
            this.kind = kind;
            this.value = value;
            this.line = line;
        }
    }

    private static final class Part {
        final int kind;
        final String text;
        final int line;

        Part(int kind, String text, int line) {
            this.kind = kind;
            this.text = text;
            this.line = line;
        }
    }

    private static final class Word {
        final int line;
        int contentLine;
        boolean braced;
        final List<Part> parts = new ArrayList<>();

        Word(int line) {
            this.line = line;
            this.contentLine = line;
        }
    }

    private static final class Command {
        final List<Word> words;
        final int line;

        Command(List<Word> words, int line) {
            this.words = words;
            this.line = line;
        }
    }

    private static final class ParamDef {
        final String name;
        final String defaultValue;
        final boolean hasDefault;
        final boolean varargs;

        ParamDef(String name, String defaultValue, boolean hasDefault, boolean varargs) {
            this.name = name;
            this.defaultValue = defaultValue;
            this.hasDefault = hasDefault;
            this.varargs = varargs;
        }
    }

    private static final class ProcDef {
        final String name;
        final List<ParamDef> params;
        final String body;
        final int bodyLine;

        ProcDef(String name, List<ParamDef> params, String body, int bodyLine) {
            this.name = name;
            this.params = params;
            this.body = body;
            this.bodyLine = bodyLine;
        }
    }

    private Signal error(String message, int line) {
        return new Signal("error", message, line);
    }

    private void charge(int line) throws Signal {
        if (budgetSteps >= maxCommands) {
            throw error("command budget exceeded (max " + maxCommands + ")", line);
        }
        budgetSteps++;
        commandsExecuted++;
    }

    private void chargeLoop(int line) throws Signal {
        if (budgetSteps >= maxCommands) {
            throw error("command budget exceeded (max " + maxCommands + ")", line);
        }
        budgetSteps++;
    }

    private void appendOutput(String text, int line) throws Signal {
        if (output.length() + text.length() > maxOutputChars) {
            throw error("output limit exceeded (max " + maxOutputChars + " chars)", line);
        }
        output.append(text);
    }

    // ---------------------------------------------------------------------------------------------
    // Script execution

    private String executeScript(String script, int startLine, Scope scope) throws Signal {
        final ScriptParser parser = new ScriptParser(this, script, startLine);
        String last = "";
        while (true) {
            final Command command = parser.parseCommand();
            if (command == null) {
                break;
            }
            last = executeCommand(command, scope);
        }
        return last;
    }

    private String executeCommand(Command command, Scope scope) throws Signal {
        charge(command.line);
        if (command.words.isEmpty()) {
            return "";
        }
        final String name = evalWord(command.words.get(0), scope, command.line);
        if (FORBIDDEN_COMMANDS.contains(name)) {
            throw error("command \"" + name + "\" is not permitted", command.line);
        }
        final int argCount = command.words.size() - 1;
        final List<String> args = new ArrayList<>(argCount);
        final List<Word> argWords = new ArrayList<>(argCount);
        for (int i = 1; i < command.words.size(); i++) {
            final Word word = command.words.get(i);
            argWords.add(word);
            args.add(evalWord(word, scope, command.line));
        }
        final ProcDef proc = procs.get(name);
        if (proc != null) {
            return invokeProc(proc, args, command.line);
        }
        final int line = command.line;
        switch (name) {
            case "set":
                return cmdSet(args, scope, line);
            case "unset":
                return cmdUnset(args, scope, line);
            case "expr":
                return cmdExpr(args, scope, line);
            case "if":
                return cmdIf(args, argWords, scope, line);
            case "while":
                return cmdWhile(args, argWords, scope, line);
            case "for":
                return cmdFor(args, argWords, scope, line);
            case "foreach":
                return cmdForeach(args, argWords, scope, line);
            case "incr":
                return cmdIncr(args, scope, line);
            case "append":
                return cmdAppend(args, scope, line);
            case "lindex":
                return cmdLindex(args, line);
            case "llength":
                return cmdLlength(args, line);
            case "lappend":
                return cmdLappend(args, scope, line);
            case "lrange":
                return cmdLrange(args, line);
            case "list":
                return formatList(args);
            case "join":
                return cmdJoin(args, line);
            case "split":
                return cmdSplit(args, line);
            case "string":
                return cmdString(args, line);
            case "puts":
                return cmdPuts(args, line);
            case "proc":
                return cmdProc(args, argWords, line);
            case "return":
                return cmdReturn(args, line);
            case "break":
                if (!args.isEmpty()) {
                    throw error("wrong # args: should be \"break\"", line);
                }
                throw new Signal("break", "", line);
            case "continue":
                if (!args.isEmpty()) {
                    throw error("wrong # args: should be \"continue\"", line);
                }
                throw new Signal("continue", "", line);
            case "eval":
                return cmdEval(args, argWords, scope, line);
            case "concat":
                return cmdConcat(args);
            case "format":
                return cmdFormat(args, line);
            case "subst":
                return cmdSubst(args, scope, line);
            default:
                throw error("invalid command name \"" + name + "\"", line);
        }
    }

    private String evalWord(Word word, Scope scope, int lineHint) throws Signal {
        final StringBuilder sb = new StringBuilder();
        for (int i = 0; i < word.parts.size(); i++) {
            final Part part = word.parts.get(i);
            if (part.kind == KIND_TEXT) {
                sb.append(part.text);
            } else if (part.kind == KIND_VAR) {
                final String value = scope.vars.get(part.text);
                if (value == null) {
                    throw error("can't read \"" + part.text + "\": no such variable", lineHint);
                }
                sb.append(value);
            } else {
                sb.append(executeScript(part.text, part.line, scope));
            }
        }
        return sb.toString();
    }

    private int bodyLine(Word word, int fallback) {
        return word.braced ? word.contentLine : fallback;
    }

    // ---------------------------------------------------------------------------------------------
    // Commands

    private String cmdSet(List<String> args, Scope scope, int line) throws Signal {
        if (args.isEmpty() || args.size() > 2) {
            throw error("wrong # args: should be \"set varName ?newValue?\"", line);
        }
        final String name = args.get(0);
        if (args.size() == 1) {
            if (!scope.vars.containsKey(name)) {
                throw error("can't read \"" + name + "\": no such variable", line);
            }
            return scope.vars.get(name);
        }
        if (name.isEmpty()) {
            throw error("can't set \"\": variable name must not be empty", line);
        }
        scope.vars.put(name, args.get(1));
        return args.get(1);
    }

    private String cmdUnset(List<String> args, Scope scope, int line) throws Signal {
        int start = 0;
        boolean nocomplain = false;
        if (!args.isEmpty() && args.get(0).equals("-nocomplain")) {
            nocomplain = true;
            start = 1;
        }
        if (start >= args.size()) {
            throw error("wrong # args: should be \"unset ?-nocomplain? varName ?varName ...?\"",
                    line);
        }
        for (int i = start; i < args.size(); i++) {
            final String name = args.get(i);
            if (!scope.vars.containsKey(name)) {
                if (!nocomplain) {
                    throw error("can't unset \"" + name + "\": no such variable", line);
                }
            } else {
                scope.vars.remove(name);
            }
        }
        return "";
    }

    private String cmdExpr(List<String> args, Scope scope, int line) throws Signal {
        if (args.isEmpty()) {
            throw error("wrong # args: should be \"expr arg ?arg ...?\"", line);
        }
        final String expression = String.join(" ", args);
        return Long.toString(evalExpr(expression, line, scope));
    }

    private String cmdIf(List<String> args, List<Word> argWords, Scope scope, int line)
            throws Signal {
        int i = 0;
        while (true) {
            if (i >= args.size()) {
                throw error("wrong # args: no expression after \"if\" argument", line);
            }
            final String condition = args.get(i);
            i++;
            if (i < args.size() && args.get(i).equals("then")) {
                i++;
            }
            if (i >= args.size()) {
                throw error("wrong # args: no script following \"if\" argument", line);
            }
            final String body = args.get(i);
            final int bodyLine = bodyLine(argWords.get(i), line);
            i++;
            if (evalExpr(condition, line, scope) != 0) {
                return executeScript(body, bodyLine, scope);
            }
            if (i >= args.size()) {
                return "";
            }
            final String next = args.get(i);
            if (next.equals("elseif")) {
                i++;
                continue;
            }
            if (next.equals("else")) {
                i++;
                if (i >= args.size()) {
                    throw error("wrong # args: no script following \"else\" argument", line);
                }
                if (i + 1 != args.size()) {
                    throw error("wrong # args: extra words after \"else\" clause in \"if\" command",
                            line);
                }
                return executeScript(args.get(i), bodyLine(argWords.get(i), line), scope);
            }
            throw error("wrong # args: extra words after \"else\" clause in \"if\" command", line);
        }
    }

    private String cmdWhile(List<String> args, List<Word> argWords, Scope scope, int line)
            throws Signal {
        if (args.size() != 2) {
            throw error("wrong # args: should be \"while test command\"", line);
        }
        final String condition = args.get(0);
        final String body = args.get(1);
        final int bodyLine = bodyLine(argWords.get(1), line);
        while (evalExpr(condition, line, scope) != 0) {
            chargeLoop(line);
            try {
                executeScript(body, bodyLine, scope);
            } catch (Signal signal) {
                if ("break".equals(signal.kind)) {
                    break;
                }
                if ("continue".equals(signal.kind)) {
                    continue;
                }
                throw signal;
            }
        }
        return "";
    }

    private String cmdFor(List<String> args, List<Word> argWords, Scope scope, int line)
            throws Signal {
        if (args.size() != 4) {
            throw error("wrong # args: should be \"for start test next command\"", line);
        }
        executeScript(args.get(0), bodyLine(argWords.get(0), line), scope);
        final String condition = args.get(1);
        final String next = args.get(2);
        final String body = args.get(3);
        final int nextLine = bodyLine(argWords.get(2), line);
        final int bodyLine = bodyLine(argWords.get(3), line);
        while (evalExpr(condition, line, scope) != 0) {
            chargeLoop(line);
            boolean stop = false;
            try {
                executeScript(body, bodyLine, scope);
            } catch (Signal signal) {
                if ("break".equals(signal.kind)) {
                    stop = true;
                } else if (!"continue".equals(signal.kind)) {
                    throw signal;
                }
            }
            if (stop) {
                break;
            }
            try {
                executeScript(next, nextLine, scope);
            } catch (Signal signal) {
                if ("break".equals(signal.kind)) {
                    break;
                }
                if (!"continue".equals(signal.kind)) {
                    throw signal;
                }
            }
        }
        return "";
    }

    private String cmdForeach(List<String> args, List<Word> argWords, Scope scope, int line)
            throws Signal {
        if (args.size() < 3 || (args.size() % 2) == 0) {
            throw error("wrong # args: should be \"foreach varList list ?varList list ...? "
                    + "command\"", line);
        }
        final int pairCount = (args.size() - 1) / 2;
        final List<List<String>> varLists = new ArrayList<>(pairCount);
        final List<List<String>> valueLists = new ArrayList<>(pairCount);
        int iterations = 0;
        for (int p = 0; p < pairCount; p++) {
            final List<String> varNames = parseList(args.get(p * 2), line);
            final List<String> values = parseList(args.get(p * 2 + 1), line);
            if (varNames.isEmpty()) {
                throw error("foreach varlist is empty", line);
            }
            varLists.add(varNames);
            valueLists.add(values);
            final int count = (values.size() + varNames.size() - 1) / varNames.size();
            if (count > iterations) {
                iterations = count;
            }
        }
        final String body = args.get(args.size() - 1);
        final int bodyLine = bodyLine(argWords.get(args.size() - 1), line);
        for (int iter = 0; iter < iterations; iter++) {
            chargeLoop(line);
            for (int p = 0; p < pairCount; p++) {
                final List<String> varNames = varLists.get(p);
                final List<String> values = valueLists.get(p);
                for (int j = 0; j < varNames.size(); j++) {
                    final int index = iter * varNames.size() + j;
                    final String value = index < values.size() ? values.get(index) : "";
                    scope.vars.put(varNames.get(j), value);
                }
            }
            try {
                executeScript(body, bodyLine, scope);
            } catch (Signal signal) {
                if ("break".equals(signal.kind)) {
                    break;
                }
                if ("continue".equals(signal.kind)) {
                    continue;
                }
                throw signal;
            }
        }
        return "";
    }

    private String cmdIncr(List<String> args, Scope scope, int line) throws Signal {
        if (args.isEmpty() || args.size() > 2) {
            throw error("wrong # args: should be \"incr varName ?increment?\"", line);
        }
        final String name = args.get(0);
        final String currentText = scope.vars.get(name);
        final long current = currentText == null || currentText.trim().isEmpty()
                ? 0 : parseInt(currentText, line);
        final long delta = args.size() == 2 ? parseInt(args.get(1), line) : 1;
        final String result = Long.toString(current + delta);
        scope.vars.put(name, result);
        return result;
    }

    private String cmdAppend(List<String> args, Scope scope, int line) throws Signal {
        if (args.isEmpty()) {
            throw error("wrong # args: should be \"append varName ?value ...?\"", line);
        }
        final String name = args.get(0);
        final String existing = scope.vars.get(name);
        final StringBuilder sb = new StringBuilder(existing == null ? "" : existing);
        for (int i = 1; i < args.size(); i++) {
            sb.append(args.get(i));
        }
        final String result = sb.toString();
        scope.vars.put(name, result);
        return result;
    }

    private String cmdLindex(List<String> args, int line) throws Signal {
        if (args.size() < 2) {
            throw error("wrong # args: should be \"lindex list ?index ...?\"", line);
        }
        String value = args.get(0);
        for (int i = 1; i < args.size(); i++) {
            final List<String> items = parseList(value, line);
            final int index = parseIndex(args.get(i), items.size(), line);
            if (index < 0 || index >= items.size()) {
                return "";
            }
            value = items.get(index);
        }
        return value;
    }

    private String cmdLlength(List<String> args, int line) throws Signal {
        if (args.size() != 1) {
            throw error("wrong # args: should be \"llength list\"", line);
        }
        return Integer.toString(parseList(args.get(0), line).size());
    }

    private String cmdLappend(List<String> args, Scope scope, int line) throws Signal {
        if (args.isEmpty()) {
            throw error("wrong # args: should be \"lappend varName ?value ...?\"", line);
        }
        final String name = args.get(0);
        final String existing = scope.vars.get(name);
        final List<String> items = existing == null || existing.trim().isEmpty()
                ? new ArrayList<>() : new ArrayList<>(parseList(existing, line));
        for (int i = 1; i < args.size(); i++) {
            items.add(args.get(i));
        }
        final String result = formatList(items);
        scope.vars.put(name, result);
        return result;
    }

    private String cmdLrange(List<String> args, int line) throws Signal {
        if (args.size() != 3) {
            throw error("wrong # args: should be \"lrange list first last\"", line);
        }
        final List<String> items = parseList(args.get(0), line);
        int first = parseIndex(args.get(1), items.size(), line);
        int last = parseIndex(args.get(2), items.size(), line);
        if (first < 0) {
            first = 0;
        }
        if (last >= items.size()) {
            last = items.size() - 1;
        }
        if (first > last || first >= items.size() || last < 0) {
            return "";
        }
        return formatList(items.subList(first, last + 1));
    }

    private String cmdJoin(List<String> args, int line) throws Signal {
        if (args.isEmpty() || args.size() > 2) {
            throw error("wrong # args: should be \"join list ?joinString?\"", line);
        }
        final List<String> items = parseList(args.get(0), line);
        final String separator = args.size() == 2 ? args.get(1) : " ";
        final StringBuilder sb = new StringBuilder();
        for (int i = 0; i < items.size(); i++) {
            if (i > 0) {
                sb.append(separator);
            }
            sb.append(items.get(i));
        }
        return sb.toString();
    }

    private String cmdSplit(List<String> args, int line) throws Signal {
        if (args.isEmpty() || args.size() > 2) {
            throw error("wrong # args: should be \"split string ?splitChars?\"", line);
        }
        final String text = args.get(0);
        final String splitChars = args.size() == 2 ? args.get(1) : " \t\n\r";
        if (text.isEmpty()) {
            return "";
        }
        final List<String> parts = new ArrayList<>();
        if (splitChars.isEmpty()) {
            for (int i = 0; i < text.length(); i++) {
                parts.add(text.substring(i, i + 1));
            }
        } else {
            final StringBuilder current = new StringBuilder();
            for (int i = 0; i < text.length(); i++) {
                final char c = text.charAt(i);
                if (splitChars.indexOf(c) >= 0) {
                    parts.add(current.toString());
                    current.setLength(0);
                } else {
                    current.append(c);
                }
            }
            parts.add(current.toString());
        }
        return formatList(parts);
    }

    private String cmdString(List<String> args, int line) throws Signal {
        if (args.isEmpty()) {
            throw error("wrong # args: should be \"string subcommand ...\"", line);
        }
        final String sub = args.get(0);
        if (sub.equals("length")) {
            if (args.size() != 2) {
                throw error("wrong # args: should be \"string length string\"", line);
            }
            return Integer.toString(args.get(1).length());
        }
        if (sub.equals("index")) {
            if (args.size() != 3) {
                throw error("wrong # args: should be \"string index string index\"", line);
            }
            final String text = args.get(1);
            final int index = parseIndex(args.get(2), text.length(), line);
            if (index < 0 || index >= text.length()) {
                return "";
            }
            return text.substring(index, index + 1);
        }
        if (sub.equals("range")) {
            if (args.size() != 4) {
                throw error("wrong # args: should be \"string range string first last\"", line);
            }
            final String text = args.get(1);
            int first = parseIndex(args.get(2), text.length(), line);
            int last = parseIndex(args.get(3), text.length(), line);
            if (first < 0) {
                first = 0;
            }
            if (last >= text.length()) {
                last = text.length() - 1;
            }
            if (first > last || first >= text.length() || last < 0) {
                return "";
            }
            return text.substring(first, last + 1);
        }
        if (sub.equals("equal") || sub.equals("compare")) {
            boolean nocase = false;
            int start = 1;
            if (args.size() > 1 && args.get(1).equals("-nocase")) {
                nocase = true;
                start = 2;
            }
            if (args.size() - start != 2) {
                throw error("wrong # args: should be \"string " + sub
                        + " ?-nocase? string1 string2\"", line);
            }
            String a = args.get(start);
            String b = args.get(start + 1);
            if (nocase) {
                a = a.toLowerCase(Locale.ROOT);
                b = b.toLowerCase(Locale.ROOT);
            }
            final int cmp = a.compareTo(b);
            if (sub.equals("equal")) {
                return cmp == 0 ? "1" : "0";
            }
            return Integer.toString(cmp < 0 ? -1 : (cmp > 0 ? 1 : 0));
        }
        if (sub.equals("tolower") || sub.equals("toupper")) {
            if (args.size() != 2) {
                throw error("wrong # args: should be \"string " + sub + " string\"", line);
            }
            return sub.equals("tolower")
                    ? args.get(1).toLowerCase(Locale.ROOT)
                    : args.get(1).toUpperCase(Locale.ROOT);
        }
        if (sub.equals("trim")) {
            if (args.size() < 2 || args.size() > 3) {
                throw error("wrong # args: should be \"string trim string ?chars?\"", line);
            }
            String chars = args.size() == 3 ? args.get(2) : " \t\n\r";
            String text = args.get(1);
            int start = 0;
            int end = text.length();
            while (start < end && chars.indexOf(text.charAt(start)) >= 0) {
                start++;
            }
            while (end > start && chars.indexOf(text.charAt(end - 1)) >= 0) {
                end--;
            }
            return text.substring(start, end);
        }
        if (sub.equals("match")) {
            boolean nocase = false;
            int start = 1;
            if (args.size() > 1 && args.get(1).equals("-nocase")) {
                nocase = true;
                start = 2;
            }
            if (args.size() - start != 2) {
                throw error("wrong # args: should be \"string match ?-nocase? pattern string\"",
                        line);
            }
            return globMatch(args.get(start), args.get(start + 1), nocase) ? "1" : "0";
        }
        throw error("bad option \"" + sub + "\": must be compare, equal, index, length, match, "
                + "range, tolower, toupper, or trim", line);
    }

    private String cmdPuts(List<String> args, int line) throws Signal {
        int index = 0;
        boolean newline = true;
        if (index < args.size() && args.get(index).equals("-nonewline")) {
            newline = false;
            index++;
        }
        final int remaining = args.size() - index;
        final String text;
        if (remaining == 1) {
            text = args.get(index);
        } else if (remaining == 2) {
            final String channel = args.get(index);
            if (!channel.equals("stdout") && !channel.equals("stderr")) {
                throw error("can not find channel named \"" + channel + "\"", line);
            }
            text = args.get(index + 1);
        } else {
            throw error("wrong # args: should be \"puts ?-nonewline? ?channelId? string\"", line);
        }
        appendOutput(text + (newline ? "\n" : ""), line);
        return "";
    }

    private String cmdProc(List<String> args, List<Word> argWords, int line) throws Signal {
        if (args.size() != 3) {
            throw error("wrong # args: should be \"proc name args body\"", line);
        }
        final String name = args.get(0);
        if (name.isEmpty()) {
            throw error("procedure name must not be empty", line);
        }
        if (FORBIDDEN_COMMANDS.contains(name)) {
            throw error("cannot define forbidden command \"" + name + "\"", line);
        }
        final List<String> rawParams = parseList(args.get(1), line);
        final List<ParamDef> params = new ArrayList<>();
        final Set<String> seen = new LinkedHashSet<>();
        for (int i = 0; i < rawParams.size(); i++) {
            final List<String> spec = parseList(rawParams.get(i), line);
            if (spec.isEmpty() || spec.size() > 2) {
                throw error("too many fields in argument specifier \"" + rawParams.get(i) + "\"",
                        line);
            }
            final String paramName = spec.get(0);
            if (paramName.isEmpty()) {
                throw error("procedure argument name must not be empty", line);
            }
            if (!seen.add(paramName)) {
                throw error("duplicate argument name \"" + paramName + "\"", line);
            }
            final boolean varargs = paramName.equals("args") && spec.size() == 1;
            if (varargs && i != rawParams.size() - 1) {
                throw error("\"args\" must be the last argument", line);
            }
            params.add(new ParamDef(paramName, spec.size() == 2 ? spec.get(1) : "",
                    spec.size() == 2, varargs));
        }
        final String body = args.get(2);
        final int bodyLine = bodyLine(argWords.get(2), line);
        procs.put(name, new ProcDef(name, params, body, bodyLine));
        return "";
    }

    private String cmdReturn(List<String> args, int line) throws Signal {
        if (args.size() > 1) {
            throw error("wrong # args: should be \"return ?result?\"", line);
        }
        throw new Signal("return", args.isEmpty() ? "" : args.get(0), line);
    }

    private String cmdEval(List<String> args, List<Word> argWords, Scope scope, int line)
            throws Signal {
        if (args.isEmpty()) {
            throw error("wrong # args: should be \"eval arg ?arg ...?\"", line);
        }
        final String script = String.join(" ", args);
        return executeScript(script, bodyLine(argWords.get(0), line), scope);
    }

    private String cmdConcat(List<String> args) {
        final StringBuilder sb = new StringBuilder();
        for (int i = 0; i < args.size(); i++) {
            final String trimmed = args.get(i).trim();
            if (trimmed.isEmpty()) {
                continue;
            }
            if (sb.length() > 0) {
                sb.append(' ');
            }
            sb.append(trimmed);
        }
        return sb.toString();
    }

    private String cmdFormat(List<String> args, int line) throws Signal {
        if (args.isEmpty()) {
            throw error("wrong # args: should be \"format formatString ?arg ...?\"", line);
        }
        final String fmt = args.get(0);
        int argIndex = 1;
        final StringBuilder sb = new StringBuilder();
        int i = 0;
        while (i < fmt.length()) {
            final char c = fmt.charAt(i);
            if (c != '%') {
                sb.append(c);
                i++;
                continue;
            }
            i++;
            if (i >= fmt.length()) {
                throw error("format string ended in middle of field specifier", line);
            }
            if (fmt.charAt(i) == '%') {
                sb.append('%');
                i++;
                continue;
            }
            boolean leftAlign = false;
            boolean zeroPad = false;
            while (i < fmt.length()) {
                final char flag = fmt.charAt(i);
                if (flag == '-') {
                    leftAlign = true;
                    i++;
                } else if (flag == '0') {
                    zeroPad = true;
                    i++;
                } else if (flag == '+' || flag == ' ' || flag == '#') {
                    i++;
                } else {
                    break;
                }
            }
            int width = -1;
            final int widthStart = i;
            while (i < fmt.length() && Character.isDigit(fmt.charAt(i))) {
                i++;
            }
            if (i > widthStart) {
                width = parseInt(fmt.substring(widthStart, i), line) > 1_000_000
                        ? 1_000_000 : (int) parseInt(fmt.substring(widthStart, i), line);
            }
            int precision = -1;
            if (i < fmt.length() && fmt.charAt(i) == '.') {
                i++;
                final int precStart = i;
                while (i < fmt.length() && Character.isDigit(fmt.charAt(i))) {
                    i++;
                }
                precision = i > precStart
                        ? (int) Math.min(parseInt(fmt.substring(precStart, i), line), 1_000_000)
                        : 0;
            }
            if (i >= fmt.length()) {
                throw error("format string ended in middle of field specifier", line);
            }
            final char conv = fmt.charAt(i);
            i++;
            if (conv == '%') {
                sb.append('%');
                continue;
            }
            if (argIndex >= args.size()) {
                throw error("not enough arguments for all format specifiers", line);
            }
            final String value = args.get(argIndex++);
            String rendered;
            if (conv == 'd' || conv == 'i' || conv == 'u') {
                rendered = Long.toString(parseInt(value, line));
            } else if (conv == 'x') {
                rendered = Long.toHexString(parseInt(value, line));
            } else if (conv == 'X') {
                rendered = Long.toHexString(parseInt(value, line)).toUpperCase(Locale.ROOT);
            } else if (conv == 'o') {
                rendered = Long.toOctalString(parseInt(value, line));
            } else if (conv == 's') {
                rendered = value;
                if (precision >= 0 && rendered.length() > precision) {
                    rendered = rendered.substring(0, precision);
                }
            } else if (conv == 'c') {
                final long code = parseInt(value, line);
                verifiedCharCode(code, line);
                rendered = new String(new char[] {(char) code});
            } else {
                throw error("bad field specifier \"" + conv + "\"", line);
            }
            final char pad = zeroPad && !leftAlign && conv != 's' && conv != 'c' ? '0' : ' ';
            if (width > rendered.length()) {
                final int padCount = width - rendered.length();
                final StringBuilder padding = new StringBuilder();
                for (int k = 0; k < padCount; k++) {
                    padding.append(pad);
                }
                rendered = leftAlign ? rendered + padding : padding + rendered;
            }
            sb.append(rendered);
        }
        return sb.toString();
    }

    private void verifiedCharCode(long code, int line) throws Signal {
        if (code < 0 || code > 0xFFFF) {
            throw error("expected character code in range 0..65535", line);
        }
    }

    private String cmdSubst(List<String> args, Scope scope, int line) throws Signal {
        if (args.size() != 1) {
            throw error("wrong # args: should be \"subst string\"", line);
        }
        final String source = args.get(0);
        final ScriptParser parser = new ScriptParser(this, source, line);
        final List<Part> parts = parser.parseParts(STOP_EOF, null);
        final StringBuilder sb = new StringBuilder();
        for (int i = 0; i < parts.size(); i++) {
            final Part part = parts.get(i);
            if (part.kind == KIND_TEXT) {
                sb.append(part.text);
            } else if (part.kind == KIND_VAR) {
                final String value = scope.vars.get(part.text);
                if (value == null) {
                    throw error("can't read \"" + part.text + "\": no such variable", line);
                }
                sb.append(value);
            } else {
                sb.append(executeScript(part.text, part.line, scope));
            }
        }
        return sb.toString();
    }

    // ---------------------------------------------------------------------------------------------
    // Procedures

    private String invokeProc(ProcDef proc, List<String> args, int callLine) throws Signal {
        final Map<String, String> localVars = new LinkedHashMap<>();
        int argIndex = 0;
        for (int i = 0; i < proc.params.size(); i++) {
            final ParamDef param = proc.params.get(i);
            if (param.varargs) {
                final List<String> rest = new ArrayList<>();
                while (argIndex < args.size()) {
                    rest.add(args.get(argIndex));
                    argIndex++;
                }
                localVars.put(param.name, formatList(rest));
            } else if (argIndex < args.size()) {
                localVars.put(param.name, args.get(argIndex));
                argIndex++;
            } else if (param.hasDefault) {
                localVars.put(param.name, param.defaultValue);
            } else {
                throw error("wrong # args: too few arguments for procedure \"" + proc.name + "\"",
                        callLine);
            }
        }
        if (argIndex < args.size()) {
            throw error("wrong # args: too many arguments for procedure \"" + proc.name + "\"",
                    callLine);
        }
        if (recursionDepth >= maxRecursionDepth) {
            throw error("recursion depth limit exceeded (max " + maxRecursionDepth + ")", callLine);
        }
        recursionDepth++;
        try {
            return executeScript(proc.body, proc.bodyLine, new Scope(localVars));
        } catch (Signal signal) {
            if ("return".equals(signal.kind)) {
                return signal.value;
            }
            if ("break".equals(signal.kind) || "continue".equals(signal.kind)) {
                throw error("invoked \"" + signal.kind + "\" outside of a loop", signal.line);
            }
            throw signal;
        } finally {
            recursionDepth--;
        }
    }

    // ---------------------------------------------------------------------------------------------
    // Expression evaluation

    private long evalExpr(String expression, int line, Scope scope) throws Signal {
        if (expression.trim().isEmpty()) {
            throw error("empty expression", line);
        }
        return new ExprParser(this, expression, line, scope).parse();
    }

    private long parseLongValue(String text, int line) throws Signal {
        final String trimmed = text.trim();
        if (trimmed.isEmpty()) {
            throw error("expected integer but got \"" + text + "\"", line);
        }
        try {
            if (trimmed.startsWith("0x") || trimmed.startsWith("0X")) {
                final String hex = trimmed.substring(2);
                if (hex.isEmpty() || hex.indexOf('-') >= 0 || hex.indexOf('+') >= 0) {
                    throw new NumberFormatException();
                }
                return Long.parseUnsignedLong(hex, 16);
            }
            return Long.parseLong(trimmed);
        } catch (NumberFormatException exception) {
            throw error("expected integer but got \"" + text + "\"", line);
        }
    }

    private long parseInt(String text, int line) throws Signal {
        return parseLongValue(text, line);
    }

    private int parseIndex(String text, int length, int line) throws Signal {
        final String trimmed = text.trim();
        if (trimmed.equals("end")) {
            return length - 1;
        }
        if (trimmed.startsWith("end-")) {
            final String rest = trimmed.substring(4).trim();
            final long offset = parseLongValue(rest, line);
            return (int) Math.max(-1, Math.min(length, length - 1L - offset));
        }
        if (trimmed.startsWith("end+")) {
            final String rest = trimmed.substring(4).trim();
            final long offset = parseLongValue(rest, line);
            return (int) Math.max(-1, Math.min(length, length - 1L + offset));
        }
        final long value = parseLongValue(trimmed, line);
        if (value > length || value < -1) {
            return value < 0 ? -1 : length;
        }
        return (int) value;
    }

    private static final class ExprParser {
        private final TclInterpreter interp;
        private final String expr;
        private final int line;
        private final Scope scope;
        private int pos;

        ExprParser(TclInterpreter interp, String expr, int line, Scope scope) {
            this.interp = interp;
            this.expr = expr;
            this.line = line;
            this.scope = scope;
        }

        long parse() throws Signal {
            final long value = parseTernary(true);
            skipSpace();
            if (pos < expr.length()) {
                throw fail("syntax error in expression: unexpected \""
                        + expr.substring(pos, Math.min(expr.length(), pos + 12)) + "\"");
            }
            return value;
        }

        private Signal fail(String message) {
            return interp.error(message, line);
        }

        private void skipSpace() {
            while (pos < expr.length() && Character.isWhitespace(expr.charAt(pos))) {
                pos++;
            }
        }

        private boolean startsWith(String token) {
            skipSpace();
            return expr.startsWith(token, pos);
        }

        private boolean matchToken(String token) {
            skipSpace();
            if (expr.startsWith(token, pos)) {
                pos += token.length();
                return true;
            }
            return false;
        }

        private boolean matchSingle(char symbol, char forbiddenNext) {
            skipSpace();
            if (pos < expr.length() && expr.charAt(pos) == symbol) {
                final char next = pos + 1 < expr.length() ? expr.charAt(pos + 1) : '\0';
                if (next != forbiddenNext) {
                    pos++;
                    return true;
                }
            }
            return false;
        }

        private long parseTernary(boolean live) throws Signal {
            final long condition = parseOr(live);
            skipSpace();
            if (pos < expr.length() && expr.charAt(pos) == '?') {
                pos++;
                final boolean chooseThen = condition != 0;
                final long thenValue = parseTernary(live && chooseThen);
                skipSpace();
                if (pos >= expr.length() || expr.charAt(pos) != ':') {
                    throw fail("syntax error in expression: missing ':' in ternary operator");
                }
                pos++;
                final long elseValue = parseTernary(live && !chooseThen);
                return chooseThen ? thenValue : elseValue;
            }
            return condition;
        }

        private long parseOr(boolean live) throws Signal {
            long left = parseAnd(live);
            while (matchToken("||")) {
                final long right = parseAnd(live && left == 0);
                left = (left != 0 || right != 0) ? 1 : 0;
            }
            return left;
        }

        private long parseAnd(boolean live) throws Signal {
            long left = parseBitOr(live);
            while (matchToken("&&")) {
                final long right = parseBitOr(live && left != 0);
                left = (left != 0 && right != 0) ? 1 : 0;
            }
            return left;
        }

        private long parseBitOr(boolean live) throws Signal {
            long left = parseBitXor(live);
            while (matchSingle('|', '|')) {
                final long right = parseBitXor(live);
                left = live ? (left | right) : 0;
            }
            return live ? left : 0;
        }

        private long parseBitXor(boolean live) throws Signal {
            long left = parseBitAnd(live);
            while (matchSingle('^', '^')) {
                final long right = parseBitAnd(live);
                left = live ? (left ^ right) : 0;
            }
            return live ? left : 0;
        }

        private long parseBitAnd(boolean live) throws Signal {
            long left = parseEquality(live);
            while (matchSingle('&', '&')) {
                final long right = parseEquality(live);
                left = live ? (left & right) : 0;
            }
            return live ? left : 0;
        }

        private long parseEquality(boolean live) throws Signal {
            long left = parseRelational(live);
            while (true) {
                if (matchToken("==")) {
                    final long right = parseRelational(live);
                    left = live ? (left == right ? 1 : 0) : 0;
                } else if (matchToken("!=")) {
                    final long right = parseRelational(live);
                    left = live ? (left != right ? 1 : 0) : 0;
                } else {
                    break;
                }
            }
            return left;
        }

        private long parseRelational(boolean live) throws Signal {
            long left = parseShift(live);
            while (true) {
                skipSpace();
                if (expr.startsWith("<=", pos)) {
                    pos += 2;
                    final long right = parseShift(live);
                    left = live ? (left <= right ? 1 : 0) : 0;
                } else if (expr.startsWith(">=", pos)) {
                    pos += 2;
                    final long right = parseShift(live);
                    left = live ? (left >= right ? 1 : 0) : 0;
                } else if (pos < expr.length() && expr.charAt(pos) == '<'
                        && !expr.startsWith("<<", pos) && !expr.startsWith("<=", pos)) {
                    pos++;
                    final long right = parseShift(live);
                    left = live ? (left < right ? 1 : 0) : 0;
                } else if (pos < expr.length() && expr.charAt(pos) == '>'
                        && !expr.startsWith(">>", pos) && !expr.startsWith(">=", pos)) {
                    pos++;
                    final long right = parseShift(live);
                    left = live ? (left > right ? 1 : 0) : 0;
                } else {
                    break;
                }
            }
            return left;
        }

        private long parseShift(boolean live) throws Signal {
            long left = parseAdd(live);
            while (true) {
                if (matchToken("<<")) {
                    final long right = parseAdd(live);
                    left = live ? (left << (right & 63)) : 0;
                } else if (matchToken(">>")) {
                    final long right = parseAdd(live);
                    left = live ? (left >> (right & 63)) : 0;
                } else {
                    break;
                }
            }
            return left;
        }

        private long parseAdd(boolean live) throws Signal {
            long left = parseMul(live);
            while (true) {
                if (matchToken("+")) {
                    final long right = parseMul(live);
                    left = live ? (left + right) : 0;
                } else if (matchToken("-")) {
                    final long right = parseMul(live);
                    left = live ? (left - right) : 0;
                } else {
                    break;
                }
            }
            return live ? left : 0;
        }

        private long parseMul(boolean live) throws Signal {
            long left = parseUnary(live);
            while (true) {
                if (matchToken("*")) {
                    final long right = parseUnary(live);
                    left = live ? (left * right) : 0;
                } else if (matchToken("/")) {
                    final long right = parseUnary(live);
                    if (live && right == 0) {
                        throw fail("divide by zero");
                    }
                    left = live ? Math.floorDiv(left, right) : 0;
                } else if (matchToken("%")) {
                    final long right = parseUnary(live);
                    if (live && right == 0) {
                        throw fail("divide by zero");
                    }
                    left = live ? Math.floorMod(left, right) : 0;
                } else {
                    break;
                }
            }
            return live ? left : 0;
        }

        private long parseUnary(boolean live) throws Signal {
            skipSpace();
            if (pos >= expr.length()) {
                throw fail("syntax error in expression: unexpected end of expression");
            }
            final char c = expr.charAt(pos);
            if (c == '!') {
                pos++;
                final long value = parseUnary(live);
                return live ? (value == 0 ? 1 : 0) : 0;
            }
            if (c == '~') {
                pos++;
                final long value = parseUnary(live);
                return live ? ~value : 0;
            }
            if (c == '-') {
                pos++;
                final long value = parseUnary(live);
                return live ? -value : 0;
            }
            if (c == '+') {
                pos++;
                return parseUnary(live);
            }
            return parsePrimary(live);
        }

        private long parsePrimary(boolean live) throws Signal {
            skipSpace();
            if (pos >= expr.length()) {
                throw fail("syntax error in expression: unexpected end of expression");
            }
            final char c = expr.charAt(pos);
            if (c == '(') {
                pos++;
                final long value = parseTernary(live);
                skipSpace();
                if (pos >= expr.length() || expr.charAt(pos) != ')') {
                    throw fail("syntax error in expression: missing ')'");
                }
                pos++;
                return value;
            }
            if (c == '[') {
                final String inner = extractExprBracket();
                if (!live) {
                    return 0;
                }
                final String result = interp.executeScript(inner, line, scope);
                return interp.parseLongValue(result, line);
            }
            if (c == '$') {
                pos++;
                final String name = parseExprVarName();
                if (!live) {
                    return 0;
                }
                final String value = scope.vars.get(name);
                if (value == null) {
                    throw fail("can't read \"" + name + "\": no such variable");
                }
                return interp.parseLongValue(value, line);
            }
            if (Character.isDigit(c)) {
                final int start = pos;
                if (c == '0' && pos + 1 < expr.length()
                        && (expr.charAt(pos + 1) == 'x' || expr.charAt(pos + 1) == 'X')) {
                    pos += 2;
                    final int hexStart = pos;
                    while (pos < expr.length() && isHexDigit(expr.charAt(pos))) {
                        pos++;
                    }
                    if (pos == hexStart) {
                        throw fail("syntax error in expression: bad hexadecimal number");
                    }
                    try {
                        return Long.parseUnsignedLong(expr.substring(hexStart, pos), 16);
                    } catch (NumberFormatException exception) {
                        throw fail("integer out of range");
                    }
                }
                while (pos < expr.length() && Character.isDigit(expr.charAt(pos))) {
                    pos++;
                }
                return interp.parseLongValue(expr.substring(start, pos), line);
            }
            if (Character.isLetter(c) || c == '_') {
                final int start = pos;
                while (pos < expr.length()
                        && (Character.isLetterOrDigit(expr.charAt(pos)) || expr.charAt(pos) == '_')) {
                    pos++;
                }
                final String word = expr.substring(start, pos).toLowerCase(Locale.ROOT);
                if (word.equals("true") || word.equals("yes") || word.equals("on")) {
                    return 1;
                }
                if (word.equals("false") || word.equals("no") || word.equals("off")) {
                    return 0;
                }
                if (!live) {
                    return 0;
                }
                throw fail("invalid bareword \"" + expr.substring(start, pos)
                        + "\" in expression");
            }
            throw fail("syntax error in expression: unexpected character '" + c + "'");
        }

        private String extractExprBracket() throws Signal {
            pos++;
            final int start = pos;
            int depth = 1;
            int braceDepth = 0;
            boolean inQuote = false;
            while (pos < expr.length()) {
                final char ch = expr.charAt(pos);
                if (ch == '\\') {
                    pos += pos + 1 < expr.length() ? 2 : 1;
                    continue;
                }
                if (braceDepth == 0 && ch == '"') {
                    inQuote = !inQuote;
                    pos++;
                    continue;
                }
                if (!inQuote && ch == '{') {
                    braceDepth++;
                    pos++;
                    continue;
                }
                if (!inQuote && ch == '}' && braceDepth > 0) {
                    braceDepth--;
                    pos++;
                    continue;
                }
                if (braceDepth == 0 && ch == '[') {
                    depth++;
                    pos++;
                    continue;
                }
                if (braceDepth == 0 && ch == ']') {
                    depth--;
                    pos++;
                    if (depth == 0) {
                        return expr.substring(start, pos - 1);
                    }
                    continue;
                }
                pos++;
            }
            throw fail("missing close-bracket in expression");
        }

        private String parseExprVarName() throws Signal {
            skipSpace();
            if (pos < expr.length() && expr.charAt(pos) == '{') {
                pos++;
                final int start = pos;
                while (pos < expr.length() && expr.charAt(pos) != '}') {
                    pos++;
                }
                if (pos >= expr.length()) {
                    throw fail("missing close-brace for variable name");
                }
                final String name = expr.substring(start, pos);
                pos++;
                return name;
            }
            final int start = pos;
            while (pos < expr.length()
                    && (Character.isLetterOrDigit(expr.charAt(pos)) || expr.charAt(pos) == '_')) {
                pos++;
            }
            if (pos == start) {
                throw fail("syntax error in expression: invalid variable reference");
            }
            return expr.substring(start, pos);
        }

        private static boolean isHexDigit(char c) {
            return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
        }
    }

    // ---------------------------------------------------------------------------------------------
    // List and string helpers

    private List<String> parseList(String text, int line) throws Signal {
        final List<String> out = new ArrayList<>();
        final int n = text.length();
        int i = 0;
        while (i < n) {
            while (i < n && isListSpace(text.charAt(i))) {
                i++;
            }
            if (i >= n) {
                break;
            }
            final char c = text.charAt(i);
            final StringBuilder sb = new StringBuilder();
            if (c == '{') {
                i++;
                int depth = 1;
                while (i < n && depth > 0) {
                    final char ch = text.charAt(i);
                    if (ch == '\\' && i + 1 < n) {
                        final char next = text.charAt(i + 1);
                        if (next == '\n') {
                            sb.append(' ');
                            i += 2;
                            while (i < n && (text.charAt(i) == ' ' || text.charAt(i) == '\t')) {
                                i++;
                            }
                        } else {
                            sb.append(ch).append(next);
                            i += 2;
                        }
                        continue;
                    }
                    if (ch == '{') {
                        depth++;
                        sb.append(ch);
                        i++;
                    } else if (ch == '}') {
                        depth--;
                        i++;
                        if (depth > 0) {
                            sb.append(ch);
                        }
                    } else {
                        sb.append(ch);
                        i++;
                    }
                }
                if (depth != 0) {
                    throw error("unmatched open brace in list", line);
                }
                if (i < n && !isListSpace(text.charAt(i))) {
                    throw error("list element in braces followed by characters", line);
                }
                out.add(sb.toString());
            } else if (c == '"') {
                i++;
                while (i < n && text.charAt(i) != '"') {
                    final char ch = text.charAt(i);
                    if (ch == '\\' && i + 1 < n) {
                        sb.append(unescapeChar(text.charAt(i + 1)));
                        i += 2;
                    } else {
                        sb.append(ch);
                        i++;
                    }
                }
                if (i >= n) {
                    throw error("unmatched open quote in list", line);
                }
                i++;
                if (i < n && !isListSpace(text.charAt(i))) {
                    throw error("list element in quotes followed by characters", line);
                }
                out.add(sb.toString());
            } else {
                while (i < n && !isListSpace(text.charAt(i))) {
                    final char ch = text.charAt(i);
                    if (ch == '\\' && i + 1 < n) {
                        sb.append(unescapeChar(text.charAt(i + 1)));
                        i += 2;
                    } else {
                        sb.append(ch);
                        i++;
                    }
                }
                out.add(sb.toString());
            }
        }
        return out;
    }

    private static boolean isListSpace(char c) {
        return Character.isWhitespace(c);
    }

    private static char unescapeChar(char c) {
        switch (c) {
            case 'n':
                return '\n';
            case 't':
                return '\t';
            case 'r':
                return '\r';
            case 'a':
                return '\u0007';
            case 'b':
                return '\b';
            case 'f':
                return '\f';
            case 'v':
                return '\u000b';
            case '\n':
                return ' ';
            default:
                return c;
        }
    }

    private static String formatList(List<String> items) {
        final StringBuilder sb = new StringBuilder();
        for (int i = 0; i < items.size(); i++) {
            if (i > 0) {
                sb.append(' ');
            }
            final String item = items.get(i);
            if (item.isEmpty()) {
                sb.append("{}");
            } else if (isSimpleListElement(item)) {
                sb.append(item);
            } else if (isBraceSafe(item)) {
                sb.append('{').append(item).append('}');
            } else {
                appendEscapedListElement(sb, item);
            }
        }
        return sb.toString();
    }

    private static boolean isSimpleListElement(String item) {
        for (int i = 0; i < item.length(); i++) {
            final char c = item.charAt(i);
            if (Character.isWhitespace(c) || c == '{' || c == '}' || c == '[' || c == ']'
                    || c == '$' || c == ';' || c == '"' || c == '\\'
                    || (i == 0 && c == '#')) {
                return false;
            }
        }
        return true;
    }

    private static boolean isBraceSafe(String item) {
        int depth = 0;
        for (int i = 0; i < item.length(); i++) {
            final char c = item.charAt(i);
            if (c == '\\') {
                if (i + 1 < item.length()) {
                    i++;
                } else {
                    return false;
                }
            } else if (c == '{') {
                depth++;
            } else if (c == '}') {
                depth--;
                if (depth < 0) {
                    return false;
                }
            }
        }
        return depth == 0;
    }

    private static void appendEscapedListElement(StringBuilder sb, String item) {
        for (int i = 0; i < item.length(); i++) {
            final char c = item.charAt(i);
            if (Character.isWhitespace(c) || c == '{' || c == '}' || c == '[' || c == ']'
                    || c == '$' || c == ';' || c == '"' || c == '\\'
                    || (i == 0 && c == '#')) {
                if (c == '\n') {
                    sb.append("\\n");
                } else if (c == '\t') {
                    sb.append("\\t");
                } else if (c == '\r') {
                    sb.append("\\r");
                } else {
                    sb.append('\\').append(c);
                }
            } else {
                sb.append(c);
            }
        }
    }

    private static boolean globMatch(String pattern, String text, boolean nocase) {
        int p = 0;
        int t = 0;
        int star = -1;
        int starText = 0;
        while (t < text.length()) {
            if (p < pattern.length()) {
                char pc = pattern.charAt(p);
                if (pc == '\\' && p + 1 < pattern.length()) {
                    pc = pattern.charAt(p + 1);
                    if (charEquals(pc, text.charAt(t), nocase)) {
                        p += 2;
                        t++;
                        continue;
                    }
                } else if (pc == '?' || charEquals(pc, text.charAt(t), nocase)) {
                    p++;
                    t++;
                    continue;
                } else if (pc == '*') {
                    star = p;
                    p++;
                    starText = t;
                    continue;
                }
            }
            if (star >= 0) {
                p = star + 1;
                starText++;
                t = starText;
            } else {
                return false;
            }
        }
        while (p < pattern.length()) {
            if (pattern.charAt(p) == '*') {
                p++;
            } else if (pattern.charAt(p) == '\\' && p + 1 < pattern.length()) {
                p += 2;
                return false;
            } else {
                return false;
            }
        }
        return true;
    }

    private static boolean charEquals(char a, char b, boolean nocase) {
        if (nocase) {
            return Character.toLowerCase(a) == Character.toLowerCase(b);
        }
        return a == b;
    }

    // ---------------------------------------------------------------------------------------------
    // Script / word parser

    private static final class ScriptParser {
        private final TclInterpreter interp;
        private final String script;
        private final int length;
        private int pos;
        private int line;

        ScriptParser(TclInterpreter interp, String script, int startLine) {
            this.interp = interp;
            this.script = script;
            this.length = script.length();
            this.line = startLine;
        }

        private boolean eof() {
            return pos >= length;
        }

        private char peek() {
            return script.charAt(pos);
        }

        private Signal fail(String message, int atLine) {
            return interp.error(message, atLine);
        }

        private void skipHorizontal() {
            while (pos < length) {
                final char c = script.charAt(pos);
                if (c == ' ' || c == '\t' || c == '\r') {
                    pos++;
                } else if (c == '\\' && pos + 1 < length && script.charAt(pos + 1) == '\n') {
                    pos += 2;
                    line++;
                    while (pos < length
                            && (script.charAt(pos) == ' ' || script.charAt(pos) == '\t')) {
                        pos++;
                    }
                } else {
                    break;
                }
            }
        }

        private void skipComment() {
            pos++;
            while (pos < length) {
                final char c = script.charAt(pos);
                if (c == '\\' && pos + 1 < length) {
                    if (script.charAt(pos + 1) == '\n') {
                        line++;
                    }
                    pos += 2;
                } else if (c == '\n') {
                    return;
                } else {
                    pos++;
                }
            }
        }

        Command parseCommand() throws Signal {
            while (true) {
                skipHorizontal();
                if (eof()) {
                    return null;
                }
                final char c = peek();
                if (c == '\n') {
                    line++;
                    pos++;
                } else if (c == ';') {
                    pos++;
                } else if (c == '#') {
                    skipComment();
                } else {
                    break;
                }
            }
            final int commandLine = line;
            final List<Word> words = new ArrayList<>();
            while (true) {
                skipHorizontal();
                if (eof()) {
                    break;
                }
                final char c = peek();
                if (c == '\n' || c == ';') {
                    break;
                }
                words.add(parseWord());
            }
            return new Command(words, commandLine);
        }

        private Word parseWord() throws Signal {
            final int wordLine = line;
            final char c = peek();
            if (c == '{') {
                return parseBracedWord();
            }
            final Word word = new Word(wordLine);
            if (c == '"') {
                pos++;
                word.parts.addAll(parseParts(STOP_QUOTE, word));
                if (eof() || peek() != '"') {
                    throw fail("missing close-quote in command", wordLine);
                }
                pos++;
                if (!eof() && !isWordDelimiter(peek())) {
                    throw fail("extra characters after close-quote", line);
                }
                return word;
            }
            word.parts.addAll(parseParts(STOP_BARE, word));
            if (word.parts.isEmpty()) {
                throw fail("empty word in command", wordLine);
            }
            return word;
        }

        private Word parseBracedWord() throws Signal {
            final int wordLine = line;
            pos++;
            final int contentLine = line;
            final StringBuilder sb = new StringBuilder();
            int depth = 1;
            while (true) {
                if (eof()) {
                    throw fail("missing close-brace in command", wordLine);
                }
                final char ch = script.charAt(pos);
                if (ch == '\\') {
                    if (pos + 1 < length) {
                        final char next = script.charAt(pos + 1);
                        if (next == '\n') {
                            pos += 2;
                            line++;
                            while (pos < length
                                    && (script.charAt(pos) == ' ' || script.charAt(pos) == '\t')) {
                                pos++;
                            }
                            sb.append(' ');
                        } else {
                            pos += 2;
                            sb.append('\\').append(next);
                        }
                        continue;
                    }
                    sb.append(ch);
                    pos++;
                    continue;
                }
                if (ch == '{') {
                    depth++;
                    sb.append(ch);
                    pos++;
                } else if (ch == '}') {
                    depth--;
                    pos++;
                    if (depth == 0) {
                        break;
                    }
                    sb.append(ch);
                } else {
                    if (ch == '\n') {
                        line++;
                    }
                    sb.append(ch);
                    pos++;
                }
            }
            if (!eof() && !isWordDelimiter(peek())) {
                throw fail("extra characters after close-brace", line);
            }
            final Word word = new Word(wordLine);
            word.braced = true;
            word.contentLine = contentLine;
            word.parts.add(new Part(KIND_TEXT, sb.toString(), contentLine));
            return word;
        }

        List<Part> parseParts(int stopMode, Word unusedWord) throws Signal {
            final List<Part> parts = new ArrayList<>();
            final StringBuilder text = new StringBuilder();
            final int startLine = line;
            while (pos < length) {
                final char c = script.charAt(pos);
                if (stopMode == STOP_QUOTE && c == '"') {
                    break;
                }
                if (stopMode == STOP_BARE) {
                    if (c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == ';') {
                        break;
                    }
                }
                if (c == '\\') {
                    appendEscape(text);
                } else if (c == '$') {
                    final boolean parsed = parseVariablePart(text, parts, startLine);
                    if (!parsed) {
                        text.append('$');
                    }
                } else if (c == '[') {
                    final int innerLine = line;
                    final String inner = extractBracketScript(startLine);
                    if (text.length() > 0) {
                        parts.add(new Part(KIND_TEXT, text.toString(), startLine));
                        text.setLength(0);
                    }
                    parts.add(new Part(KIND_CMD, inner, innerLine));
                } else {
                    if (c == '\n') {
                        line++;
                    }
                    text.append(c);
                    pos++;
                }
            }
            if (text.length() > 0) {
                parts.add(new Part(KIND_TEXT, text.toString(), startLine));
            }
            return parts;
        }

        private void appendEscape(StringBuilder text) {
            pos++;
            if (eof()) {
                text.append('\\');
                return;
            }
            final char c = script.charAt(pos);
            pos++;
            if (c == '\n') {
                line++;
                while (pos < length && (script.charAt(pos) == ' ' || script.charAt(pos) == '\t')) {
                    pos++;
                }
                text.append(' ');
            } else {
                text.append(unescapeChar(c));
            }
        }

        private boolean parseVariablePart(StringBuilder text, List<Part> parts,
                int atLine) throws Signal {
            final int startPos = pos;
            pos++;
            if (eof()) {
                pos = startPos + 1;
                return false;
            }
            final String name;
            if (peek() == '{') {
                pos++;
                final int nameStart = pos;
                while (pos < length && peek() != '}') {
                    if (peek() == '\n') {
                        line++;
                    }
                    pos++;
                }
                if (eof()) {
                    throw fail("missing close-brace for variable name", atLine);
                }
                name = script.substring(nameStart, pos);
                pos++;
            } else {
                final int nameStart = pos;
                while (pos < length && isVarNameChar(script.charAt(pos))) {
                    pos++;
                }
                if (pos == nameStart) {
                    pos = startPos + 1;
                    return false;
                }
                name = script.substring(nameStart, pos);
            }
            if (text.length() > 0) {
                parts.add(new Part(KIND_TEXT, text.toString(), atLine));
                text.setLength(0);
            }
            parts.add(new Part(KIND_VAR, name, atLine));
            return true;
        }

        private String extractBracketScript(int wordLine) throws Signal {
            pos++;
            final int start = pos;
            int depth = 1;
            int braceDepth = 0;
            boolean inQuote = false;
            while (pos < length) {
                final char ch = script.charAt(pos);
                if (ch == '\\') {
                    if (pos + 1 < length) {
                        if (script.charAt(pos + 1) == '\n') {
                            line++;
                        }
                        pos += 2;
                    } else {
                        pos++;
                    }
                    continue;
                }
                if (braceDepth == 0 && ch == '"') {
                    inQuote = !inQuote;
                    pos++;
                    continue;
                }
                if (!inQuote && ch == '{') {
                    braceDepth++;
                    pos++;
                    continue;
                }
                if (!inQuote && ch == '}' && braceDepth > 0) {
                    braceDepth--;
                    pos++;
                    continue;
                }
                if (braceDepth == 0 && ch == '[') {
                    depth++;
                    pos++;
                    continue;
                }
                if (braceDepth == 0 && ch == ']') {
                    depth--;
                    pos++;
                    if (depth == 0) {
                        return script.substring(start, pos - 1);
                    }
                    continue;
                }
                if (ch == '\n') {
                    line++;
                }
                pos++;
            }
            throw fail("missing close-bracket in command substitution", wordLine);
        }

        private static boolean isVarNameChar(char c) {
            return Character.isLetterOrDigit(c) || c == '_';
        }

        private static boolean isWordDelimiter(char c) {
            return c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == ';';
        }
    }
}
