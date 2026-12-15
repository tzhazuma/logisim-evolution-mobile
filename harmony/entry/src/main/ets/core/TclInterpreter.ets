/**
 * Bounded, deterministic, side-effect-free Tcl subset interpreter for mobile use.
 *
 * Supports word parsing with braces, double quotes, backslash escapes, variable
 * substitution ($name, ${name}), command substitution ([...]), comments, and
 * semicolon/newline command separators. No filesystem, process, network or
 * time-dependent commands exist; unknown or dangerous command names are rejected.
 * Evaluation is bounded by a command budget, a recursion depth limit and an output
 * limit. Variables and procedures persist across eval() calls.
 */

export class TclOptions {
  private maxCommandsValue: number = 10000;
  private maxRecursionDepthValue: number = 200;
  private maxOutputCharsValue: number = 1000000;

  setMaxCommands(value: number): TclOptions {
    this.maxCommandsValue = value;
    return this;
  }

  setMaxRecursionDepth(value: number): TclOptions {
    this.maxRecursionDepthValue = value;
    return this;
  }

  setMaxOutputChars(value: number): TclOptions {
    this.maxOutputCharsValue = value;
    return this;
  }

  maxCommands(): number {
    return this.maxCommandsValue;
  }

  maxRecursionDepth(): number {
    return this.maxRecursionDepthValue;
  }

  maxOutputChars(): number {
    return this.maxOutputCharsValue;
  }
}

export class TclResult {
  readonly success: boolean;
  readonly result: string;
  readonly output: string;
  readonly error: string;
  readonly commandsExecuted: number;

  constructor(success: boolean, result: string, output: string, error: string,
    commandsExecuted: number) {
    this.success = success;
    this.result = result;
    this.output = output;
    this.error = error;
    this.commandsExecuted = commandsExecuted;
  }
}

class TclSignal extends Error {
  readonly kind: string;
  readonly value: string;
  readonly line: number;

  constructor(kind: string, value: string, line: number) {
    super(value);
    this.name = 'TclSignal';
    this.kind = kind;
    this.value = value;
    this.line = line;
  }
}

class TclScope {
  vars: Map<string, string>;

  constructor(vars: Map<string, string>) {
    this.vars = vars;
  }
}

class TclPart {
  readonly kind: number;
  readonly text: string;
  readonly line: number;

  constructor(kind: number, text: string, line: number) {
    this.kind = kind;
    this.text = text;
    this.line = line;
  }
}

class TclWord {
  readonly line: number;
  contentLine: number;
  braced: boolean = false;
  readonly parts: TclPart[] = [];

  constructor(line: number) {
    this.line = line;
    this.contentLine = line;
  }
}

class TclCommand {
  readonly words: TclWord[];
  readonly line: number;

  constructor(words: TclWord[], line: number) {
    this.words = words;
    this.line = line;
  }
}

class TclParamDef {
  readonly name: string;
  readonly defaultValue: string;
  readonly hasDefault: boolean;
  readonly varargs: boolean;

  constructor(name: string, defaultValue: string, hasDefault: boolean, varargs: boolean) {
    this.name = name;
    this.defaultValue = defaultValue;
    this.hasDefault = hasDefault;
    this.varargs = varargs;
  }
}

class TclProcDef {
  readonly name: string;
  readonly params: TclParamDef[];
  readonly body: string;
  readonly bodyLine: number;

  constructor(name: string, params: TclParamDef[], body: string, bodyLine: number) {
    this.name = name;
    this.params = params;
    this.body = body;
    this.bodyLine = bodyLine;
  }
}

export class TclInterpreter {
  static readonly DEFAULT_MAX_COMMANDS: number = 10000;
  static readonly DEFAULT_MAX_RECURSION_DEPTH: number = 200;
  static readonly DEFAULT_MAX_OUTPUT_CHARS: number = 1000000;

  static readonly KIND_TEXT: number = 0;
  static readonly KIND_VAR: number = 1;
  static readonly KIND_CMD: number = 2;

  static readonly STOP_BARE: number = 0;
  static readonly STOP_QUOTE: number = 1;
  static readonly STOP_EOF: number = 2;

  private static readonly FORBIDDEN_COMMANDS: string[] = [
    'exec', 'open', 'close', 'socket', 'source', 'load', 'unload', 'package',
    'file', 'glob', 'cd', 'pwd', 'exit', 'kill', 'pid', 'after', 'vwait',
    'fconfigure', 'flush', 'gets', 'read', 'seek', 'tell', 'env', 'environment',
    'interp', 'namespace', 'trace', 'rename', 'unknown', 'apply', 'uplevel',
    'upvar', 'global', 'history', 'time', 'clock', 'encoding', 'dde', 'registry',
    'chan', 'oo', 'auto_execok', 'send', 'bind', 'update', 'tclsh', 'system', 'shell'
  ];

  private readonly maxCommands: number;
  private readonly maxRecursionDepth: number;
  private readonly maxOutputChars: number;

  private readonly globalVars: Map<string, string> = new Map<string, string>();
  private readonly procs: Map<string, TclProcDef> = new Map<string, TclProcDef>();
  private output: string = '';
  private commandsExecuted: number = 0;
  private budgetSteps: number = 0;
  private recursionDepth: number = 0;

  constructor(options: TclOptions | null = null) {
    const opts: TclOptions = options === null ? new TclOptions() : options;
    if (opts.maxCommands() < 1) {
      throw new Error('maxCommands must be >= 1');
    }
    if (opts.maxRecursionDepth() < 1) {
      throw new Error('maxRecursionDepth must be >= 1');
    }
    if (opts.maxOutputChars() < 1) {
      throw new Error('maxOutputChars must be >= 1');
    }
    this.maxCommands = opts.maxCommands();
    this.maxRecursionDepth = opts.maxRecursionDepth();
    this.maxOutputChars = opts.maxOutputChars();
  }

  getVariable(name: string): string {
    const value: string | undefined = this.globalVars.get(name);
    return value === undefined ? '' : value;
  }

  hasVariable(name: string): boolean {
    return this.globalVars.has(name);
  }

  setVariable(name: string, value: string): void {
    if (name.length > 0) {
      this.globalVars.set(name, value);
    }
  }

  evalScript(script: string): TclResult {
    return this.eval(script);
  }

  eval(script: string): TclResult {
    this.output = '';
    this.commandsExecuted = 0;
    this.budgetSteps = 0;
    this.recursionDepth = 0;
    const scope: TclScope = new TclScope(this.globalVars);
    try {
      const result: string = this.executeScript(script, 1, scope);
      return new TclResult(true, result, this.output, '', this.commandsExecuted);
    } catch (err) {
      const signal: TclSignal = err as TclSignal;
      if (signal.kind === 'return') {
        return new TclResult(true, signal.value, this.output, '', this.commandsExecuted);
      }
      let message: string = signal.value;
      if (signal.kind === 'break') {
        message = 'invoked "break" outside of a loop';
      } else if (signal.kind === 'continue') {
        message = 'invoked "continue" outside of a loop';
      }
      if (signal.line > 0) {
        message = 'line ' + String(signal.line) + ': ' + message;
      }
      return new TclResult(false, '', this.output, message, this.commandsExecuted);
    }
  }

  // -------------------------------------------------------------------------------------------
  // Error / budget helpers

  error(message: string, line: number): TclSignal {
    return new TclSignal('error', message, line);
  }

  private charge(line: number): void {
    if (this.budgetSteps >= this.maxCommands) {
      throw this.error('command budget exceeded (max ' + String(this.maxCommands) + ')', line);
    }
    this.budgetSteps++;
    this.commandsExecuted++;
  }

  private chargeLoop(line: number): void {
    if (this.budgetSteps >= this.maxCommands) {
      throw this.error('command budget exceeded (max ' + String(this.maxCommands) + ')', line);
    }
    this.budgetSteps++;
  }

  private appendOutput(text: string, line: number): void {
    if (this.output.length + text.length > this.maxOutputChars) {
      throw this.error('output limit exceeded (max ' + String(this.maxOutputChars) + ' chars)', line);
    }
    this.output += text;
  }

  // -------------------------------------------------------------------------------------------
  // Script execution

  executeScript(script: string, startLine: number, scope: TclScope): string {
    const parser: TclScriptParser = new TclScriptParser(this, script, startLine);
    let last: string = '';
    while (true) {
      const command: TclCommand | null = parser.parseCommand();
      if (command === null) {
        break;
      }
      last = this.executeCommand(command, scope);
    }
    return last;
  }

  private executeCommand(command: TclCommand, scope: TclScope): string {
    this.charge(command.line);
    if (command.words.length === 0) {
      return '';
    }
    const name: string = this.evalWord(command.words[0], scope, command.line);
    if (TclInterpreter.FORBIDDEN_COMMANDS.indexOf(name) >= 0) {
      throw this.error('command "' + name + '" is not permitted', command.line);
    }
    const argCount: number = command.words.length - 1;
    const args: string[] = [];
    const argWords: TclWord[] = [];
    for (let i: number = 1; i < command.words.length; i++) {
      const word: TclWord = command.words[i];
      argWords.push(word);
      args.push(this.evalWord(word, scope, command.line));
    }
    const proc: TclProcDef | undefined = this.procs.get(name);
    if (proc !== undefined) {
      return this.invokeProc(proc, args, command.line);
    }
    const line: number = command.line;
    if (name === 'set') {
      return this.cmdSet(args, scope, line);
    }
    if (name === 'unset') {
      return this.cmdUnset(args, scope, line);
    }
    if (name === 'expr') {
      return this.cmdExpr(args, scope, line);
    }
    if (name === 'if') {
      return this.cmdIf(args, argWords, scope, line);
    }
    if (name === 'while') {
      return this.cmdWhile(args, argWords, scope, line);
    }
    if (name === 'for') {
      return this.cmdFor(args, argWords, scope, line);
    }
    if (name === 'foreach') {
      return this.cmdForeach(args, argWords, scope, line);
    }
    if (name === 'incr') {
      return this.cmdIncr(args, scope, line);
    }
    if (name === 'append') {
      return this.cmdAppend(args, scope, line);
    }
    if (name === 'lindex') {
      return this.cmdLindex(args, line);
    }
    if (name === 'llength') {
      return this.cmdLlength(args, line);
    }
    if (name === 'lappend') {
      return this.cmdLappend(args, scope, line);
    }
    if (name === 'lrange') {
      return this.cmdLrange(args, line);
    }
    if (name === 'list') {
      return TclInterpreter.formatList(args);
    }
    if (name === 'join') {
      return this.cmdJoin(args, line);
    }
    if (name === 'split') {
      return this.cmdSplit(args, line);
    }
    if (name === 'string') {
      return this.cmdString(args, line);
    }
    if (name === 'puts') {
      return this.cmdPuts(args, line);
    }
    if (name === 'proc') {
      return this.cmdProc(args, argWords, line);
    }
    if (name === 'return') {
      return this.cmdReturn(args, line);
    }
    if (name === 'break') {
      if (args.length !== 0) {
        throw this.error('wrong # args: should be "break"', line);
      }
      throw new TclSignal('break', '', line);
    }
    if (name === 'continue') {
      if (args.length !== 0) {
        throw this.error('wrong # args: should be "continue"', line);
      }
      throw new TclSignal('continue', '', line);
    }
    if (name === 'eval') {
      return this.cmdEval(args, argWords, scope, line);
    }
    if (name === 'concat') {
      return this.cmdConcat(args);
    }
    if (name === 'format') {
      return this.cmdFormat(args, line);
    }
    if (name === 'subst') {
      return this.cmdSubst(args, scope, line);
    }
    throw this.error('invalid command name "' + name + '"', line);
  }

  private evalWord(word: TclWord, scope: TclScope, lineHint: number): string {
    let sb: string = '';
    for (let i: number = 0; i < word.parts.length; i++) {
      const part: TclPart = word.parts[i];
      if (part.kind === TclInterpreter.KIND_TEXT) {
        sb += part.text;
      } else if (part.kind === TclInterpreter.KIND_VAR) {
        const value: string | undefined = scope.vars.get(part.text);
        if (value === undefined) {
          throw this.error('can\'t read "' + part.text + '": no such variable', lineHint);
        }
        sb += value;
      } else {
        sb += this.executeScript(part.text, part.line, scope);
      }
    }
    return sb;
  }

  private bodyLine(word: TclWord, fallback: number): number {
    return word.braced ? word.contentLine : fallback;
  }

  // -------------------------------------------------------------------------------------------
  // Commands

  private cmdSet(args: string[], scope: TclScope, line: number): string {
    if (args.length === 0 || args.length > 2) {
      throw this.error('wrong # args: should be "set varName ?newValue?"', line);
    }
    const name: string = args[0];
    if (args.length === 1) {
      if (!scope.vars.has(name)) {
        throw this.error('can\'t read "' + name + '": no such variable', line);
      }
      const value: string | undefined = scope.vars.get(name);
      return value === undefined ? '' : value;
    }
    if (name.length === 0) {
      throw this.error('can\'t set "": variable name must not be empty', line);
    }
    scope.vars.set(name, args[1]);
    return args[1];
  }

  private cmdUnset(args: string[], scope: TclScope, line: number): string {
    let start: number = 0;
    let nocomplain: boolean = false;
    if (args.length > 0 && args[0] === '-nocomplain') {
      nocomplain = true;
      start = 1;
    }
    if (start >= args.length) {
      throw this.error('wrong # args: should be "unset ?-nocomplain? varName ?varName ...?"',
        line);
    }
    for (let i: number = start; i < args.length; i++) {
      const name: string = args[i];
      if (!scope.vars.has(name)) {
        if (!nocomplain) {
          throw this.error('can\'t unset "' + name + '": no such variable', line);
        }
      } else {
        scope.vars.delete(name);
      }
    }
    return '';
  }

  private cmdExpr(args: string[], scope: TclScope, line: number): string {
    if (args.length === 0) {
      throw this.error('wrong # args: should be "expr arg ?arg ...?"', line);
    }
    return this.formatNumber(this.evalExpr(args.join(' '), line, scope));
  }

  private cmdIf(args: string[], argWords: TclWord[], scope: TclScope, line: number): string {
    let i: number = 0;
    while (true) {
      if (i >= args.length) {
        throw this.error('wrong # args: no expression after "if" argument', line);
      }
      const condition: string = args[i];
      i++;
      if (i < args.length && args[i] === 'then') {
        i++;
      }
      if (i >= args.length) {
        throw this.error('wrong # args: no script following "if" argument', line);
      }
      const body: string = args[i];
      const bodyStart: number = this.bodyLine(argWords[i], line);
      i++;
      if (this.evalExpr(condition, line, scope) !== 0) {
        return this.executeScript(body, bodyStart, scope);
      }
      if (i >= args.length) {
        return '';
      }
      const next: string = args[i];
      if (next === 'elseif') {
        i++;
        continue;
      }
      if (next === 'else') {
        i++;
        if (i >= args.length) {
          throw this.error('wrong # args: no script following "else" argument', line);
        }
        if (i + 1 !== args.length) {
          throw this.error('wrong # args: extra words after "else" clause in "if" command',
            line);
        }
        return this.executeScript(args[i], this.bodyLine(argWords[i], line), scope);
      }
      throw this.error('wrong # args: extra words after "else" clause in "if" command', line);
    }
  }

  private cmdWhile(args: string[], argWords: TclWord[], scope: TclScope, line: number): string {
    if (args.length !== 2) {
      throw this.error('wrong # args: should be "while test command"', line);
    }
    const condition: string = args[0];
    const body: string = args[1];
    const bodyStart: number = this.bodyLine(argWords[1], line);
    while (this.evalExpr(condition, line, scope) !== 0) {
      this.chargeLoop(line);
      let action: string = '';
      try {
        this.executeScript(body, bodyStart, scope);
      } catch (err) {
        const signal: TclSignal = err as TclSignal;
        if (signal.kind === 'break') {
          action = 'break';
        } else if (signal.kind === 'continue') {
          action = 'continue';
        } else {
          throw signal;
        }
      }
      if (action === 'break') {
        break;
      }
    }
    return '';
  }

  private cmdFor(args: string[], argWords: TclWord[], scope: TclScope, line: number): string {
    if (args.length !== 4) {
      throw this.error('wrong # args: should be "for start test next command"', line);
    }
    this.executeScript(args[0], this.bodyLine(argWords[0], line), scope);
    const condition: string = args[1];
    const next: string = args[2];
    const body: string = args[3];
    const nextLine: number = this.bodyLine(argWords[2], line);
    const bodyStart: number = this.bodyLine(argWords[3], line);
    while (this.evalExpr(condition, line, scope) !== 0) {
      this.chargeLoop(line);
      let stop: boolean = false;
      try {
        this.executeScript(body, bodyStart, scope);
      } catch (err) {
        const signal: TclSignal = err as TclSignal;
        if (signal.kind === 'break') {
          stop = true;
        } else if (signal.kind !== 'continue') {
          throw signal;
        }
      }
      if (stop) {
        break;
      }
      try {
        this.executeScript(next, nextLine, scope);
      } catch (err) {
        const signal: TclSignal = err as TclSignal;
        if (signal.kind === 'break') {
          break;
        }
        if (signal.kind !== 'continue') {
          throw signal;
        }
      }
    }
    return '';
  }

  private cmdForeach(args: string[], argWords: TclWord[], scope: TclScope, line: number): string {
    if (args.length < 3 || (args.length % 2) === 0) {
      throw this.error('wrong # args: should be "foreach varList list ?varList list ...? command"',
        line);
    }
    const pairCount: number = (args.length - 1) / 2;
    const varLists: string[][] = [];
    const valueLists: string[][] = [];
    let iterations: number = 0;
    for (let p: number = 0; p < pairCount; p++) {
      const varNames: string[] = this.parseList(args[p * 2], line);
      const values: string[] = this.parseList(args[p * 2 + 1], line);
      if (varNames.length === 0) {
        throw this.error('foreach varlist is empty', line);
      }
      varLists.push(varNames);
      valueLists.push(values);
      const count: number = Math.floor((values.length + varNames.length - 1) / varNames.length);
      if (count > iterations) {
        iterations = count;
      }
    }
    const body: string = args[args.length - 1];
    const bodyStart: number = this.bodyLine(argWords[args.length - 1], line);
    for (let iter: number = 0; iter < iterations; iter++) {
      this.chargeLoop(line);
      for (let p: number = 0; p < pairCount; p++) {
        const varNames: string[] = varLists[p];
        const values: string[] = valueLists[p];
        for (let j: number = 0; j < varNames.length; j++) {
          const index: number = iter * varNames.length + j;
          const value: string = index < values.length ? values[index] : '';
          scope.vars.set(varNames[j], value);
        }
      }
      try {
        this.executeScript(body, bodyStart, scope);
      } catch (err) {
        const signal: TclSignal = err as TclSignal;
        if (signal.kind === 'break') {
          break;
        }
        if (signal.kind !== 'continue') {
          throw signal;
        }
      }
    }
    return '';
  }

  private cmdIncr(args: string[], scope: TclScope, line: number): string {
    if (args.length === 0 || args.length > 2) {
      throw this.error('wrong # args: should be "incr varName ?increment?"', line);
    }
    const name: string = args[0];
    const currentText: string | undefined = scope.vars.get(name);
    const current: number = currentText === undefined || currentText.trim().length === 0
      ? 0 : this.parseInteger(currentText, line);
    const delta: number = args.length === 2 ? this.parseInteger(args[1], line) : 1;
    const result: string = this.formatNumber(current + delta);
    scope.vars.set(name, result);
    return result;
  }

  private cmdAppend(args: string[], scope: TclScope, line: number): string {
    if (args.length === 0) {
      throw this.error('wrong # args: should be "append varName ?value ...?"', line);
    }
    const name: string = args[0];
    const existing: string | undefined = scope.vars.get(name);
    let result: string = existing === undefined ? '' : existing;
    for (let i: number = 1; i < args.length; i++) {
      result += args[i];
    }
    scope.vars.set(name, result);
    return result;
  }

  private cmdLindex(args: string[], line: number): string {
    if (args.length < 2) {
      throw this.error('wrong # args: should be "lindex list ?index ...?"', line);
    }
    let value: string = args[0];
    for (let i: number = 1; i < args.length; i++) {
      const items: string[] = this.parseList(value, line);
      const index: number = this.parseIndex(args[i], items.length, line);
      if (index < 0 || index >= items.length) {
        return '';
      }
      value = items[index];
    }
    return value;
  }

  private cmdLlength(args: string[], line: number): string {
    if (args.length !== 1) {
      throw this.error('wrong # args: should be "llength list"', line);
    }
    return this.formatNumber(this.parseList(args[0], line).length);
  }

  private cmdLappend(args: string[], scope: TclScope, line: number): string {
    if (args.length === 0) {
      throw this.error('wrong # args: should be "lappend varName ?value ...?"', line);
    }
    const name: string = args[0];
    const existing: string | undefined = scope.vars.get(name);
    const items: string[] = existing === undefined || existing.trim().length === 0
      ? [] : this.parseList(existing, line);
    for (let i: number = 1; i < args.length; i++) {
      items.push(args[i]);
    }
    const result: string = TclInterpreter.formatList(items);
    scope.vars.set(name, result);
    return result;
  }

  private cmdLrange(args: string[], line: number): string {
    if (args.length !== 3) {
      throw this.error('wrong # args: should be "lrange list first last"', line);
    }
    const items: string[] = this.parseList(args[0], line);
    let first: number = this.parseIndex(args[1], items.length, line);
    let last: number = this.parseIndex(args[2], items.length, line);
    if (first < 0) {
      first = 0;
    }
    if (last >= items.length) {
      last = items.length - 1;
    }
    if (first > last || first >= items.length || last < 0) {
      return '';
    }
    const selected: string[] = [];
    for (let i: number = first; i <= last; i++) {
      selected.push(items[i]);
    }
    return TclInterpreter.formatList(selected);
  }

  private cmdJoin(args: string[], line: number): string {
    if (args.length === 0 || args.length > 2) {
      throw this.error('wrong # args: should be "join list ?joinString?"', line);
    }
    const items: string[] = this.parseList(args[0], line);
    const separator: string = args.length === 2 ? args[1] : ' ';
    let sb: string = '';
    for (let i: number = 0; i < items.length; i++) {
      if (i > 0) {
        sb += separator;
      }
      sb += items[i];
    }
    return sb;
  }

  private cmdSplit(args: string[], line: number): string {
    if (args.length === 0 || args.length > 2) {
      throw this.error('wrong # args: should be "split string ?splitChars?"', line);
    }
    const text: string = args[0];
    const splitChars: string = args.length === 2 ? args[1] : ' \t\n\r';
    if (text.length === 0) {
      return '';
    }
    const parts: string[] = [];
    if (splitChars.length === 0) {
      for (let i: number = 0; i < text.length; i++) {
        parts.push(text.substring(i, i + 1));
      }
    } else {
      let current: string = '';
      for (let i: number = 0; i < text.length; i++) {
        const c: string = text.charAt(i);
        if (splitChars.indexOf(c) >= 0) {
          parts.push(current);
          current = '';
        } else {
          current += c;
        }
      }
      parts.push(current);
    }
    return TclInterpreter.formatList(parts);
  }

  private cmdString(args: string[], line: number): string {
    if (args.length === 0) {
      throw this.error('wrong # args: should be "string subcommand ..."', line);
    }
    const sub: string = args[0];
    if (sub === 'length') {
      if (args.length !== 2) {
        throw this.error('wrong # args: should be "string length string"', line);
      }
      return this.formatNumber(args[1].length);
    }
    if (sub === 'index') {
      if (args.length !== 3) {
        throw this.error('wrong # args: should be "string index string index"', line);
      }
      const text: string = args[1];
      const index: number = this.parseIndex(args[2], text.length, line);
      if (index < 0 || index >= text.length) {
        return '';
      }
      return text.substring(index, index + 1);
    }
    if (sub === 'range') {
      if (args.length !== 4) {
        throw this.error('wrong # args: should be "string range string first last"', line);
      }
      const text: string = args[1];
      let first: number = this.parseIndex(args[2], text.length, line);
      let last: number = this.parseIndex(args[3], text.length, line);
      if (first < 0) {
        first = 0;
      }
      if (last >= text.length) {
        last = text.length - 1;
      }
      if (first > last || first >= text.length || last < 0) {
        return '';
      }
      return text.substring(first, last + 1);
    }
    if (sub === 'equal' || sub === 'compare') {
      let nocase: boolean = false;
      let start: number = 1;
      if (args.length > 1 && args[1] === '-nocase') {
        nocase = true;
        start = 2;
      }
      if (args.length - start !== 2) {
        throw this.error('wrong # args: should be "string ' + sub + ' ?-nocase? string1 string2"',
          line);
      }
      let a: string = args[start];
      let b: string = args[start + 1];
      if (nocase) {
        a = a.toLowerCase();
        b = b.toLowerCase();
      }
      let cmp: number = 0;
      if (a < b) {
        cmp = -1;
      } else if (a > b) {
        cmp = 1;
      }
      if (sub === 'equal') {
        return cmp === 0 ? '1' : '0';
      }
      return this.formatNumber(cmp);
    }
    if (sub === 'tolower' || sub === 'toupper') {
      if (args.length !== 2) {
        throw this.error('wrong # args: should be "string ' + sub + ' string"', line);
      }
      return sub === 'tolower' ? args[1].toLowerCase() : args[1].toUpperCase();
    }
    if (sub === 'trim') {
      if (args.length < 2 || args.length > 3) {
        throw this.error('wrong # args: should be "string trim string ?chars?"', line);
      }
      const chars: string = args.length === 3 ? args[2] : ' \t\n\r';
      const text: string = args[1];
      let start: number = 0;
      let end: number = text.length;
      while (start < end && chars.indexOf(text.charAt(start)) >= 0) {
        start++;
      }
      while (end > start && chars.indexOf(text.charAt(end - 1)) >= 0) {
        end--;
      }
      return text.substring(start, end);
    }
    if (sub === 'match') {
      let nocase: boolean = false;
      let start: number = 1;
      if (args.length > 1 && args[1] === '-nocase') {
        nocase = true;
        start = 2;
      }
      if (args.length - start !== 2) {
        throw this.error('wrong # args: should be "string match ?-nocase? pattern string"', line);
      }
      return TclInterpreter.globMatch(args[start], args[start + 1], nocase) ? '1' : '0';
    }
    throw this.error('bad option "' + sub + '": must be compare, equal, index, length, match, ' +
      'range, tolower, toupper, or trim', line);
  }

  private cmdPuts(args: string[], line: number): string {
    let index: number = 0;
    let newline: boolean = true;
    if (index < args.length && args[index] === '-nonewline') {
      newline = false;
      index++;
    }
    const remaining: number = args.length - index;
    let text: string = '';
    if (remaining === 1) {
      text = args[index];
    } else if (remaining === 2) {
      const channel: string = args[index];
      if (channel !== 'stdout' && channel !== 'stderr') {
        throw this.error('can not find channel named "' + channel + '"', line);
      }
      text = args[index + 1];
    } else {
      throw this.error('wrong # args: should be "puts ?-nonewline? ?channelId? string"', line);
    }
    this.appendOutput(text + (newline ? '\n' : ''), line);
    return '';
  }

  private cmdProc(args: string[], argWords: TclWord[], line: number): string {
    if (args.length !== 3) {
      throw this.error('wrong # args: should be "proc name args body"', line);
    }
    const name: string = args[0];
    if (name.length === 0) {
      throw this.error('procedure name must not be empty', line);
    }
    if (TclInterpreter.FORBIDDEN_COMMANDS.indexOf(name) >= 0) {
      throw this.error('cannot define forbidden command "' + name + '"', line);
    }
    const rawParams: string[] = this.parseList(args[1], line);
    const params: TclParamDef[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i: number = 0; i < rawParams.length; i++) {
      const spec: string[] = this.parseList(rawParams[i], line);
      if (spec.length === 0 || spec.length > 2) {
        throw this.error('too many fields in argument specifier "' + rawParams[i] + '"', line);
      }
      const paramName: string = spec[0];
      if (paramName.length === 0) {
        throw this.error('procedure argument name must not be empty', line);
      }
      if (seen.has(paramName)) {
        throw this.error('duplicate argument name "' + paramName + '"', line);
      }
      seen.add(paramName);
      const varargs: boolean = paramName === 'args' && spec.length === 1;
      if (varargs && i !== rawParams.length - 1) {
        throw this.error('"args" must be the last argument', line);
      }
      params.push(new TclParamDef(paramName, spec.length === 2 ? spec[1] : '',
        spec.length === 2, varargs));
    }
    const body: string = args[2];
    const bodyStart: number = this.bodyLine(argWords[2], line);
    this.procs.set(name, new TclProcDef(name, params, body, bodyStart));
    return '';
  }

  private cmdReturn(args: string[], line: number): string {
    if (args.length > 1) {
      throw this.error('wrong # args: should be "return ?result?"', line);
    }
    throw new TclSignal('return', args.length === 0 ? '' : args[0], line);
  }

  private cmdEval(args: string[], argWords: TclWord[], scope: TclScope, line: number): string {
    if (args.length === 0) {
      throw this.error('wrong # args: should be "eval arg ?arg ...?"', line);
    }
    return this.executeScript(args.join(' '), this.bodyLine(argWords[0], line), scope);
  }

  private cmdConcat(args: string[]): string {
    let sb: string = '';
    for (let i: number = 0; i < args.length; i++) {
      const trimmed: string = args[i].trim();
      if (trimmed.length === 0) {
        continue;
      }
      if (sb.length > 0) {
        sb += ' ';
      }
      sb += trimmed;
    }
    return sb;
  }

  private cmdFormat(args: string[], line: number): string {
    if (args.length === 0) {
      throw this.error('wrong # args: should be "format formatString ?arg ...?"', line);
    }
    const fmt: string = args[0];
    let argIndex: number = 1;
    let sb: string = '';
    let i: number = 0;
    while (i < fmt.length) {
      const c: string = fmt.charAt(i);
      if (c !== '%') {
        sb += c;
        i++;
        continue;
      }
      i++;
      if (i >= fmt.length) {
        throw this.error('format string ended in middle of field specifier', line);
      }
      if (fmt.charAt(i) === '%') {
        sb += '%';
        i++;
        continue;
      }
      let leftAlign: boolean = false;
      let zeroPad: boolean = false;
      while (i < fmt.length) {
        const flag: string = fmt.charAt(i);
        if (flag === '-') {
          leftAlign = true;
          i++;
        } else if (flag === '0') {
          zeroPad = true;
          i++;
        } else if (flag === '+' || flag === ' ' || flag === '#') {
          i++;
        } else {
          break;
        }
      }
      let width: number = -1;
      const widthStart: number = i;
      while (i < fmt.length && TclInterpreter.isDigitChar(fmt.charAt(i))) {
        i++;
      }
      if (i > widthStart) {
        width = Math.min(this.parseInteger(fmt.substring(widthStart, i), line), 1000000);
      }
      let precision: number = -1;
      if (i < fmt.length && fmt.charAt(i) === '.') {
        i++;
        const precStart: number = i;
        while (i < fmt.length && TclInterpreter.isDigitChar(fmt.charAt(i))) {
          i++;
        }
        precision = i > precStart
          ? Math.min(this.parseInteger(fmt.substring(precStart, i), line), 1000000) : 0;
      }
      if (i >= fmt.length) {
        throw this.error('format string ended in middle of field specifier', line);
      }
      const conv: string = fmt.charAt(i);
      i++;
      if (conv === '%') {
        sb += '%';
        continue;
      }
      if (argIndex >= args.length) {
        throw this.error('not enough arguments for all format specifiers', line);
      }
      const value: string = args[argIndex];
      argIndex++;
      let rendered: string = '';
      if (conv === 'd' || conv === 'i' || conv === 'u') {
        rendered = this.formatNumber(this.parseInteger(value, line));
      } else if (conv === 'x') {
        rendered = this.hexString(this.parseInteger(value, line), false);
      } else if (conv === 'X') {
        rendered = this.hexString(this.parseInteger(value, line), true);
      } else if (conv === 'o') {
        rendered = this.octalString(this.parseInteger(value, line));
      } else if (conv === 's') {
        rendered = value;
        if (precision >= 0 && rendered.length > precision) {
          rendered = rendered.substring(0, precision);
        }
      } else if (conv === 'c') {
        const code: number = this.parseInteger(value, line);
        if (code < 0 || code > 65535) {
          throw this.error('expected character code in range 0..65535', line);
        }
        rendered = String.fromCharCode(code);
      } else {
        throw this.error('bad field specifier "' + conv + '"', line);
      }
      const pad: string = zeroPad && !leftAlign && conv !== 's' && conv !== 'c' ? '0' : ' ';
      if (width > rendered.length) {
        let padding: string = '';
        for (let k: number = 0; k < width - rendered.length; k++) {
          padding += pad;
        }
        rendered = leftAlign ? rendered + padding : padding + rendered;
      }
      sb += rendered;
    }
    return sb;
  }

  private cmdSubst(args: string[], scope: TclScope, line: number): string {
    if (args.length !== 1) {
      throw this.error('wrong # args: should be "subst string"', line);
    }
    const parser: TclScriptParser = new TclScriptParser(this, args[0], line);
    const parts: TclPart[] = parser.parseParts(TclInterpreter.STOP_EOF);
    let sb: string = '';
    for (let i: number = 0; i < parts.length; i++) {
      const part: TclPart = parts[i];
      if (part.kind === TclInterpreter.KIND_TEXT) {
        sb += part.text;
      } else if (part.kind === TclInterpreter.KIND_VAR) {
        const value: string | undefined = scope.vars.get(part.text);
        if (value === undefined) {
          throw this.error('can\'t read "' + part.text + '": no such variable', line);
        }
        sb += value;
      } else {
        sb += this.executeScript(part.text, part.line, scope);
      }
    }
    return sb;
  }

  // -------------------------------------------------------------------------------------------
  // Procedures

  private invokeProc(proc: TclProcDef, args: string[], callLine: number): string {
    const localVars: Map<string, string> = new Map<string, string>();
    let argIndex: number = 0;
    for (let i: number = 0; i < proc.params.length; i++) {
      const param: TclParamDef = proc.params[i];
      if (param.varargs) {
        const rest: string[] = [];
        while (argIndex < args.length) {
          rest.push(args[argIndex]);
          argIndex++;
        }
        localVars.set(param.name, TclInterpreter.formatList(rest));
      } else if (argIndex < args.length) {
        localVars.set(param.name, args[argIndex]);
        argIndex++;
      } else if (param.hasDefault) {
        localVars.set(param.name, param.defaultValue);
      } else {
        throw this.error('wrong # args: too few arguments for procedure "' + proc.name + '"',
          callLine);
      }
    }
    if (argIndex < args.length) {
      throw this.error('wrong # args: too many arguments for procedure "' + proc.name + '"',
        callLine);
    }
    if (this.recursionDepth >= this.maxRecursionDepth) {
      throw this.error('recursion depth limit exceeded (max ' +
        String(this.maxRecursionDepth) + ')', callLine);
    }
    this.recursionDepth++;
    try {
      return this.executeScript(proc.body, proc.bodyLine, new TclScope(localVars));
    } catch (err) {
      const signal: TclSignal = err as TclSignal;
      if (signal.kind === 'return') {
        return signal.value;
      }
      if (signal.kind === 'break' || signal.kind === 'continue') {
        throw this.error('invoked "' + signal.kind + '" outside of a loop', signal.line);
      }
      throw signal;
    } finally {
      this.recursionDepth--;
    }
  }

  // -------------------------------------------------------------------------------------------
  // Numbers and expressions

  private formatNumber(value: number): string {
    if (value === 0) {
      return '0';
    }
    return String(value);
  }

  private evalExpr(expression: string, line: number, scope: TclScope): number {
    if (expression.trim().length === 0) {
      throw this.error('empty expression', line);
    }
    return new TclExprParser(this, expression, line, scope).parse();
  }

  parseLongValue(text: string, line: number): number {
    const trimmed: string = text.trim();
    if (trimmed.length === 0) {
      throw this.error('expected integer but got "' + text + '"', line);
    }
    let i: number = 0;
    let negative: boolean = false;
    if (trimmed.charAt(0) === '+') {
      i = 1;
    } else if (trimmed.charAt(0) === '-') {
      negative = true;
      i = 1;
    }
    let base: number = 10;
    if (i + 1 < trimmed.length && trimmed.charAt(i) === '0' &&
      (trimmed.charAt(i + 1) === 'x' || trimmed.charAt(i + 1) === 'X')) {
      base = 16;
      i += 2;
    }
    let digits: number = 0;
    let value: number = 0;
    while (i < trimmed.length) {
      const c: string = trimmed.charAt(i);
      const code: number = c.charCodeAt(0);
      let digit: number = -1;
      if (code >= 48 && code <= 57) {
        digit = code - 48;
      } else if (base === 16 && code >= 97 && code <= 102) {
        digit = code - 87;
      } else if (base === 16 && code >= 65 && code <= 70) {
        digit = code - 55;
      }
      if (digit < 0 || digit >= base) {
        throw this.error('expected integer but got "' + text + '"', line);
      }
      value = value * base + digit;
      if (!Number.isSafeInteger(value)) {
        throw this.error('integer out of range', line);
      }
      digits++;
      i++;
    }
    if (digits === 0) {
      throw this.error('expected integer but got "' + text + '"', line);
    }
    return negative ? -value : value;
  }

  parseInteger(text: string, line: number): number {
    return this.parseLongValue(text, line);
  }

  private parseIndex(text: string, length: number, line: number): number {
    const trimmed: string = text.trim();
    if (trimmed === 'end') {
      return length - 1;
    }
    if (trimmed.startsWith('end-')) {
      const offset: number = this.parseLongValue(trimmed.substring(4).trim(), line);
      return Math.max(-1, Math.min(length, length - 1 - offset));
    }
    if (trimmed.startsWith('end+')) {
      const offset: number = this.parseLongValue(trimmed.substring(4).trim(), line);
      return Math.max(-1, Math.min(length, length - 1 + offset));
    }
    const value: number = this.parseLongValue(trimmed, line);
    if (value > length || value < -1) {
      return value < 0 ? -1 : length;
    }
    return value;
  }

  static isDigitChar(c: string): boolean {
    const code: number = c.charCodeAt(0);
    return code >= 48 && code <= 57;
  }

  static isLetterChar(c: string): boolean {
    const code: number = c.charCodeAt(0);
    return (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
  }

  static isLetterOrDigitChar(c: string): boolean {
    return TclInterpreter.isLetterChar(c) || TclInterpreter.isDigitChar(c);
  }

  static isVarNameChar(c: string): boolean {
    return TclInterpreter.isLetterOrDigitChar(c) || c === '_';
  }

  static isHexDigitChar(c: string): boolean {
    const code: number = c.charCodeAt(0);
    return (code >= 48 && code <= 57) || (code >= 97 && code <= 102) ||
      (code >= 65 && code <= 70);
  }

  private hexString(value: number, upper: boolean): string {
    if (value < 0) {
      const wrapped: number = value + Math.ceil(-value / 4294967296) * 4294967296;
      const text: string = wrapped.toString(16);
      return upper ? text.toUpperCase() : text;
    }
    const text: string = value.toString(16);
    return upper ? text.toUpperCase() : text;
  }

  private octalString(value: number): string {
    if (value < 0) {
      return '-' + (-value).toString(8);
    }
    return value.toString(8);
  }

  // -------------------------------------------------------------------------------------------
  // List and string helpers

  private parseList(text: string, line: number): string[] {
    const out: string[] = [];
    const n: number = text.length;
    let i: number = 0;
    while (i < n) {
      while (i < n && TclInterpreter.isListSpace(text.charAt(i))) {
        i++;
      }
      if (i >= n) {
        break;
      }
      const c: string = text.charAt(i);
      let sb: string = '';
      if (c === '{') {
        i++;
        let depth: number = 1;
        while (i < n && depth > 0) {
          const ch: string = text.charAt(i);
          if (ch === '\\' && i + 1 < n) {
            const next: string = text.charAt(i + 1);
            if (next === '\n') {
              sb += ' ';
              i += 2;
              while (i < n && (text.charAt(i) === ' ' || text.charAt(i) === '\t')) {
                i++;
              }
            } else {
              sb += ch + next;
              i += 2;
            }
            continue;
          }
          if (ch === '{') {
            depth++;
            sb += ch;
            i++;
          } else if (ch === '}') {
            depth--;
            i++;
            if (depth > 0) {
              sb += ch;
            }
          } else {
            sb += ch;
            i++;
          }
        }
        if (depth !== 0) {
          throw this.error('unmatched open brace in list', line);
        }
        if (i < n && !TclInterpreter.isListSpace(text.charAt(i))) {
          throw this.error('list element in braces followed by characters', line);
        }
        out.push(sb);
      } else if (c === '"') {
        i++;
        while (i < n && text.charAt(i) !== '"') {
          const ch: string = text.charAt(i);
          if (ch === '\\' && i + 1 < n) {
            sb += TclInterpreter.unescapeChar(text.charAt(i + 1));
            i += 2;
          } else {
            sb += ch;
            i++;
          }
        }
        if (i >= n) {
          throw this.error('unmatched open quote in list', line);
        }
        i++;
        if (i < n && !TclInterpreter.isListSpace(text.charAt(i))) {
          throw this.error('list element in quotes followed by characters', line);
        }
        out.push(sb);
      } else {
        while (i < n && !TclInterpreter.isListSpace(text.charAt(i))) {
          const ch: string = text.charAt(i);
          if (ch === '\\' && i + 1 < n) {
            sb += TclInterpreter.unescapeChar(text.charAt(i + 1));
            i += 2;
          } else {
            sb += ch;
            i++;
          }
        }
        out.push(sb);
      }
    }
    return out;
  }

  private static isListSpace(c: string): boolean {
    return c === ' ' || c === '\t' || c === '\n' || c === '\r' || c === '\f' ||
      c === '\u000b';
  }

  static unescapeChar(c: string): string {
    if (c === 'n') {
      return '\n';
    }
    if (c === 't') {
      return '\t';
    }
    if (c === 'r') {
      return '\r';
    }
    if (c === 'a') {
      return '\u0007';
    }
    if (c === 'b') {
      return '\b';
    }
    if (c === 'f') {
      return '\f';
    }
    if (c === 'v') {
      return '\u000b';
    }
    if (c === '\n') {
      return ' ';
    }
    return c;
  }

  private static formatList(items: string[]): string {
    let sb: string = '';
    for (let i: number = 0; i < items.length; i++) {
      if (i > 0) {
        sb += ' ';
      }
      const item: string = items[i];
      if (item.length === 0) {
        sb += '{}';
      } else if (TclInterpreter.isSimpleListElement(item)) {
        sb += item;
      } else if (TclInterpreter.isBraceSafe(item)) {
        sb += '{' + item + '}';
      } else {
        sb += TclInterpreter.escapeListElement(item);
      }
    }
    return sb;
  }

  private static isSimpleListElement(item: string): boolean {
    for (let i: number = 0; i < item.length; i++) {
      const c: string = item.charAt(i);
      if (TclInterpreter.isListSpace(c) || c === '{' || c === '}' || c === '[' || c === ']' ||
        c === '$' || c === ';' || c === '"' || c === '\\' || (i === 0 && c === '#')) {
        return false;
      }
    }
    return true;
  }

  private static isBraceSafe(item: string): boolean {
    let depth: number = 0;
    for (let i: number = 0; i < item.length; i++) {
      const c: string = item.charAt(i);
      if (c === '\\') {
        if (i + 1 < item.length) {
          i++;
        } else {
          return false;
        }
      } else if (c === '{') {
        depth++;
      } else if (c === '}') {
        depth--;
        if (depth < 0) {
          return false;
        }
      }
    }
    return depth === 0;
  }

  private static escapeListElement(item: string): string {
    let sb: string = '';
    for (let i: number = 0; i < item.length; i++) {
      const c: string = item.charAt(i);
      if (TclInterpreter.isListSpace(c) || c === '{' || c === '}' || c === '[' || c === ']' ||
        c === '$' || c === ';' || c === '"' || c === '\\' || (i === 0 && c === '#')) {
        if (c === '\n') {
          sb += '\\n';
        } else if (c === '\t') {
          sb += '\\t';
        } else if (c === '\r') {
          sb += '\\r';
        } else {
          sb += '\\' + c;
        }
      } else {
        sb += c;
      }
    }
    return sb;
  }

  private static globMatch(pattern: string, text: string, nocase: boolean): boolean {
    let p: number = 0;
    let t: number = 0;
    let star: number = -1;
    let starText: number = 0;
    while (t < text.length) {
      if (p < pattern.length) {
        let pc: string = pattern.charAt(p);
        if (pc === '\\' && p + 1 < pattern.length) {
          pc = pattern.charAt(p + 1);
          if (TclInterpreter.charEquals(pc, text.charAt(t), nocase)) {
            p += 2;
            t++;
            continue;
          }
        } else if (pc === '?' || TclInterpreter.charEquals(pc, text.charAt(t), nocase)) {
          p++;
          t++;
          continue;
        } else if (pc === '*') {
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
    while (p < pattern.length) {
      if (pattern.charAt(p) === '*') {
        p++;
      } else {
        return false;
      }
    }
    return true;
  }

  private static charEquals(a: string, b: string, nocase: boolean): boolean {
    if (nocase) {
      return a.toLowerCase() === b.toLowerCase();
    }
    return a === b;
  }
}

class TclExprParser {
  private readonly interp: TclInterpreter;
  private readonly expr: string;
  private readonly line: number;
  private readonly scope: TclScope;
  private pos: number = 0;

  constructor(interp: TclInterpreter, expr: string, line: number, scope: TclScope) {
    this.interp = interp;
    this.expr = expr;
    this.line = line;
    this.scope = scope;
  }

  parse(): number {
    const value: number = this.parseTernary(true);
    this.skipSpace();
    if (this.pos < this.expr.length) {
      throw this.fail('syntax error in expression: unexpected "' +
        this.expr.substring(this.pos, Math.min(this.expr.length, this.pos + 12)) + '"');
    }
    return value;
  }

  private fail(message: string): TclSignal {
    return this.interp.error(message, this.line);
  }

  private skipSpace(): void {
    while (this.pos < this.expr.length) {
      const c: string = this.expr.charAt(this.pos);
      if (c === ' ' || c === '\t' || c === '\n' || c === '\r' || c === '\f') {
        this.pos++;
      } else {
        break;
      }
    }
  }

  private matchToken(token: string): boolean {
    this.skipSpace();
    if (this.expr.substring(this.pos, this.pos + token.length) === token) {
      this.pos += token.length;
      return true;
    }
    return false;
  }

  private matchSingle(symbol: string, forbiddenNext: string): boolean {
    this.skipSpace();
    if (this.pos < this.expr.length && this.expr.charAt(this.pos) === symbol) {
      const next: string = this.pos + 1 < this.expr.length
        ? this.expr.charAt(this.pos + 1) : '';
      if (next !== forbiddenNext) {
        this.pos++;
        return true;
      }
    }
    return false;
  }

  private parseTernary(live: boolean): number {
    const condition: number = this.parseOr(live);
    this.skipSpace();
    if (this.pos < this.expr.length && this.expr.charAt(this.pos) === '?') {
      this.pos++;
      const chooseThen: boolean = condition !== 0;
      const thenValue: number = this.parseTernary(live && chooseThen);
      this.skipSpace();
      if (this.pos >= this.expr.length || this.expr.charAt(this.pos) !== ':') {
        throw this.fail('syntax error in expression: missing \':\' in ternary operator');
      }
      this.pos++;
      const elseValue: number = this.parseTernary(live && !chooseThen);
      return chooseThen ? thenValue : elseValue;
    }
    return condition;
  }

  private parseOr(live: boolean): number {
    let left: number = this.parseAnd(live);
    while (this.matchToken('||')) {
      const right: number = this.parseAnd(live && left === 0);
      left = (left !== 0 || right !== 0) ? 1 : 0;
    }
    return left;
  }

  private parseAnd(live: boolean): number {
    let left: number = this.parseBitOr(live);
    while (this.matchToken('&&')) {
      const right: number = this.parseBitOr(live && left !== 0);
      left = (left !== 0 && right !== 0) ? 1 : 0;
    }
    return left;
  }

  private parseBitOr(live: boolean): number {
    let left: number = this.parseBitXor(live);
    while (this.matchSingle('|', '|')) {
      const right: number = this.parseBitXor(live);
      left = live ? (left | right) : 0;
    }
    return live ? left : 0;
  }

  private parseBitXor(live: boolean): number {
    let left: number = this.parseBitAnd(live);
    while (this.matchSingle('^', '^')) {
      const right: number = this.parseBitAnd(live);
      left = live ? (left ^ right) : 0;
    }
    return live ? left : 0;
  }

  private parseBitAnd(live: boolean): number {
    let left: number = this.parseEquality(live);
    while (this.matchSingle('&', '&')) {
      const right: number = this.parseEquality(live);
      left = live ? (left & right) : 0;
    }
    return live ? left : 0;
  }

  private parseEquality(live: boolean): number {
    let left: number = this.parseRelational(live);
    while (true) {
      if (this.matchToken('==')) {
        const right: number = this.parseRelational(live);
        left = live ? (left === right ? 1 : 0) : 0;
      } else if (this.matchToken('!=')) {
        const right: number = this.parseRelational(live);
        left = live ? (left !== right ? 1 : 0) : 0;
      } else {
        break;
      }
    }
    return left;
  }

  private parseRelational(live: boolean): number {
    let left: number = this.parseShift(live);
    while (true) {
      this.skipSpace();
      const rest: string = this.expr.substring(this.pos);
      if (rest.startsWith('<=')) {
        this.pos += 2;
        const right: number = this.parseShift(live);
        left = live ? (left <= right ? 1 : 0) : 0;
      } else if (rest.startsWith('>=')) {
        this.pos += 2;
        const right: number = this.parseShift(live);
        left = live ? (left >= right ? 1 : 0) : 0;
      } else if (rest.startsWith('<') && !rest.startsWith('<<')) {
        this.pos++;
        const right: number = this.parseShift(live);
        left = live ? (left < right ? 1 : 0) : 0;
      } else if (rest.startsWith('>') && !rest.startsWith('>>')) {
        this.pos++;
        const right: number = this.parseShift(live);
        left = live ? (left > right ? 1 : 0) : 0;
      } else {
        break;
      }
    }
    return left;
  }

  private parseShift(live: boolean): number {
    let left: number = this.parseAdd(live);
    while (true) {
      if (this.matchToken('<<')) {
        const right: number = this.parseAdd(live);
        left = live ? (left << (right & 31)) : 0;
      } else if (this.matchToken('>>')) {
        const right: number = this.parseAdd(live);
        left = live ? (left >> (right & 31)) : 0;
      } else {
        break;
      }
    }
    return left;
  }

  private parseAdd(live: boolean): number {
    let left: number = this.parseMul(live);
    while (true) {
      if (this.matchToken('+')) {
        const right: number = this.parseMul(live);
        left = live ? (left + right) : 0;
      } else if (this.matchToken('-')) {
        const right: number = this.parseMul(live);
        left = live ? (left - right) : 0;
      } else {
        break;
      }
    }
    return live ? left : 0;
  }

  private parseMul(live: boolean): number {
    let left: number = this.parseUnary(live);
    while (true) {
      if (this.matchToken('*')) {
        const right: number = this.parseUnary(live);
        left = live ? (left * right) : 0;
      } else if (this.matchToken('/')) {
        const right: number = this.parseUnary(live);
        if (live && right === 0) {
          throw this.fail('divide by zero');
        }
        left = live ? Math.floor(left / right) : 0;
      } else if (this.matchToken('%')) {
        const right: number = this.parseUnary(live);
        if (live && right === 0) {
          throw this.fail('divide by zero');
        }
        left = live ? left - Math.floor(left / right) * right : 0;
      } else {
        break;
      }
    }
    return live ? left : 0;
  }

  private parseUnary(live: boolean): number {
    this.skipSpace();
    if (this.pos >= this.expr.length) {
      throw this.fail('syntax error in expression: unexpected end of expression');
    }
    const c: string = this.expr.charAt(this.pos);
    if (c === '!') {
      this.pos++;
      const value: number = this.parseUnary(live);
      return live ? (value === 0 ? 1 : 0) : 0;
    }
    if (c === '~') {
      this.pos++;
      const value: number = this.parseUnary(live);
      return live ? ~value : 0;
    }
    if (c === '-') {
      this.pos++;
      const value: number = this.parseUnary(live);
      return live ? -value : 0;
    }
    if (c === '+') {
      this.pos++;
      return this.parseUnary(live);
    }
    return this.parsePrimary(live);
  }

  private parsePrimary(live: boolean): number {
    this.skipSpace();
    if (this.pos >= this.expr.length) {
      throw this.fail('syntax error in expression: unexpected end of expression');
    }
    const c: string = this.expr.charAt(this.pos);
    if (c === '(') {
      this.pos++;
      const value: number = this.parseTernary(live);
      this.skipSpace();
      if (this.pos >= this.expr.length || this.expr.charAt(this.pos) !== ')') {
        throw this.fail('syntax error in expression: missing \')\'');
      }
      this.pos++;
      return value;
    }
    if (c === '[') {
      const inner: string = this.extractBracket();
      if (!live) {
        return 0;
      }
      const result: string = this.interp.executeScript(inner, this.line, this.scope);
      return this.interp.parseLongValue(result, this.line);
    }
    if (c === '$') {
      this.pos++;
      const name: string = this.parseExprVarName();
      if (!live) {
        return 0;
      }
      const value: string | undefined = this.scope.vars.get(name);
      if (value === undefined) {
        throw this.fail('can\'t read "' + name + '": no such variable');
      }
      return this.interp.parseLongValue(value, this.line);
    }
    if (TclInterpreter.isDigitChar(c)) {
      const start: number = this.pos;
      if (c === '0' && this.pos + 1 < this.expr.length &&
        (this.expr.charAt(this.pos + 1) === 'x' || this.expr.charAt(this.pos + 1) === 'X')) {
        this.pos += 2;
        const hexStart: number = this.pos;
        while (this.pos < this.expr.length &&
          TclInterpreter.isHexDigitChar(this.expr.charAt(this.pos))) {
          this.pos++;
        }
        if (this.pos === hexStart) {
          throw this.fail('syntax error in expression: bad hexadecimal number');
        }
        const hexText: string = this.expr.substring(hexStart, this.pos);
        const value: number = Number.parseInt(hexText, 16);
        if (!Number.isSafeInteger(value)) {
          throw this.fail('integer out of range');
        }
        return value;
      }
      while (this.pos < this.expr.length &&
        TclInterpreter.isDigitChar(this.expr.charAt(this.pos))) {
        this.pos++;
      }
      return this.interp.parseLongValue(this.expr.substring(start, this.pos), this.line);
    }
    if (TclInterpreter.isLetterChar(c) || c === '_') {
      const start: number = this.pos;
      while (this.pos < this.expr.length &&
        (TclInterpreter.isLetterOrDigitChar(this.expr.charAt(this.pos)) ||
          this.expr.charAt(this.pos) === '_')) {
        this.pos++;
      }
      const word: string = this.expr.substring(start, this.pos).toLowerCase();
      if (word === 'true' || word === 'yes' || word === 'on') {
        return 1;
      }
      if (word === 'false' || word === 'no' || word === 'off') {
        return 0;
      }
      if (!live) {
        return 0;
      }
      throw this.fail('invalid bareword "' + this.expr.substring(start, this.pos) +
        '" in expression');
    }
    throw this.fail('syntax error in expression: unexpected character \'' + c + '\'');
  }

  private extractBracket(): string {
    this.pos++;
    const start: number = this.pos;
    let depth: number = 1;
    let braceDepth: number = 0;
    let inQuote: boolean = false;
    while (this.pos < this.expr.length) {
      const ch: string = this.expr.charAt(this.pos);
      if (ch === '\\') {
        this.pos += this.pos + 1 < this.expr.length ? 2 : 1;
        continue;
      }
      if (braceDepth === 0 && ch === '"') {
        inQuote = !inQuote;
        this.pos++;
        continue;
      }
      if (!inQuote && ch === '{') {
        braceDepth++;
        this.pos++;
        continue;
      }
      if (!inQuote && ch === '}' && braceDepth > 0) {
        braceDepth--;
        this.pos++;
        continue;
      }
      if (braceDepth === 0 && ch === '[') {
        depth++;
        this.pos++;
        continue;
      }
      if (braceDepth === 0 && ch === ']') {
        depth--;
        this.pos++;
        if (depth === 0) {
          return this.expr.substring(start, this.pos - 1);
        }
        continue;
      }
      this.pos++;
    }
    throw this.fail('missing close-bracket in expression');
  }

  private parseExprVarName(): string {
    this.skipSpace();
    if (this.pos < this.expr.length && this.expr.charAt(this.pos) === '{') {
      this.pos++;
      const start: number = this.pos;
      while (this.pos < this.expr.length && this.expr.charAt(this.pos) !== '}') {
        this.pos++;
      }
      if (this.pos >= this.expr.length) {
        throw this.fail('missing close-brace for variable name');
      }
      const name: string = this.expr.substring(start, this.pos);
      this.pos++;
      return name;
    }
    const start: number = this.pos;
    while (this.pos < this.expr.length &&
      (TclInterpreter.isLetterOrDigitChar(this.expr.charAt(this.pos)) ||
        this.expr.charAt(this.pos) === '_')) {
      this.pos++;
    }
    if (this.pos === start) {
      throw this.fail('syntax error in expression: invalid variable reference');
    }
    return this.expr.substring(start, this.pos);
  }
}

class TclScriptParser {
  private readonly interp: TclInterpreter;
  private readonly script: string;
  private readonly length: number;
  private pos: number = 0;
  private line: number;

  constructor(interp: TclInterpreter, script: string, startLine: number) {
    this.interp = interp;
    this.script = script;
    this.length = script.length;
    this.line = startLine;
  }

  private eof(): boolean {
    return this.pos >= this.length;
  }

  private peek(): string {
    return this.script.charAt(this.pos);
  }

  private fail(message: string, atLine: number): TclSignal {
    return this.interp.error(message, atLine);
  }

  private skipHorizontal(): void {
    while (this.pos < this.length) {
      const c: string = this.script.charAt(this.pos);
      if (c === ' ' || c === '\t' || c === '\r') {
        this.pos++;
      } else if (c === '\\' && this.pos + 1 < this.length &&
        this.script.charAt(this.pos + 1) === '\n') {
        this.pos += 2;
        this.line++;
        while (this.pos < this.length &&
          (this.script.charAt(this.pos) === ' ' || this.script.charAt(this.pos) === '\t')) {
          this.pos++;
        }
      } else {
        break;
      }
    }
  }

  private skipComment(): void {
    this.pos++;
    while (this.pos < this.length) {
      const c: string = this.script.charAt(this.pos);
      if (c === '\\' && this.pos + 1 < this.length) {
        if (this.script.charAt(this.pos + 1) === '\n') {
          this.line++;
        }
        this.pos += 2;
      } else if (c === '\n') {
        return;
      } else {
        this.pos++;
      }
    }
  }

  parseCommand(): TclCommand | null {
    while (true) {
      this.skipHorizontal();
      if (this.eof()) {
        return null;
      }
      const c: string = this.peek();
      if (c === '\n') {
        this.line++;
        this.pos++;
      } else if (c === ';') {
        this.pos++;
      } else if (c === '#') {
        this.skipComment();
      } else {
        break;
      }
    }
    const commandLine: number = this.line;
    const words: TclWord[] = [];
    while (true) {
      this.skipHorizontal();
      if (this.eof()) {
        break;
      }
      const c: string = this.peek();
      if (c === '\n' || c === ';') {
        break;
      }
      words.push(this.parseWord());
    }
    return new TclCommand(words, commandLine);
  }

  private parseWord(): TclWord {
    const wordLine: number = this.line;
    const c: string = this.peek();
    if (c === '{') {
      return this.parseBracedWord();
    }
    const word: TclWord = new TclWord(wordLine);
    if (c === '"') {
      this.pos++;
      const parts: TclPart[] = this.parseParts(TclInterpreter.STOP_QUOTE);
      for (let i: number = 0; i < parts.length; i++) {
        word.parts.push(parts[i]);
      }
      if (this.eof() || this.peek() !== '"') {
        throw this.fail('missing close-quote in command', wordLine);
      }
      this.pos++;
      if (!this.eof() && !TclScriptParser.isWordDelimiter(this.peek())) {
        throw this.fail('extra characters after close-quote', this.line);
      }
      return word;
    }
    const parts: TclPart[] = this.parseParts(TclInterpreter.STOP_BARE);
    for (let i: number = 0; i < parts.length; i++) {
      word.parts.push(parts[i]);
    }
    return word;
  }

  private parseBracedWord(): TclWord {
    const wordLine: number = this.line;
    this.pos++;
    const contentLine: number = this.line;
    let sb: string = '';
    let depth: number = 1;
    while (true) {
      if (this.eof()) {
        throw this.fail('missing close-brace in command', wordLine);
      }
      const ch: string = this.script.charAt(this.pos);
      if (ch === '\\') {
        if (this.pos + 1 < this.length) {
          const next: string = this.script.charAt(this.pos + 1);
          if (next === '\n') {
            this.pos += 2;
            this.line++;
            while (this.pos < this.length &&
              (this.script.charAt(this.pos) === ' ' || this.script.charAt(this.pos) === '\t')) {
              this.pos++;
            }
            sb += ' ';
          } else {
            this.pos += 2;
            sb += '\\' + next;
          }
          continue;
        }
        sb += ch;
        this.pos++;
        continue;
      }
      if (ch === '{') {
        depth++;
        sb += ch;
        this.pos++;
      } else if (ch === '}') {
        depth--;
        this.pos++;
        if (depth === 0) {
          break;
        }
        sb += ch;
      } else {
        if (ch === '\n') {
          this.line++;
        }
        sb += ch;
        this.pos++;
      }
    }
    if (!this.eof() && !TclScriptParser.isWordDelimiter(this.peek())) {
      throw this.fail('extra characters after close-brace', this.line);
    }
    const word: TclWord = new TclWord(wordLine);
    word.braced = true;
    word.contentLine = contentLine;
    word.parts.push(new TclPart(TclInterpreter.KIND_TEXT, sb, contentLine));
    return word;
  }

  parseParts(stopMode: number): TclPart[] {
    const parts: TclPart[] = [];
    let text: string = '';
    const startLine: number = this.line;
    const isStopBare: boolean = stopMode === TclInterpreter.STOP_BARE;
    const isStopQuote: boolean = stopMode === TclInterpreter.STOP_QUOTE;
    while (this.pos < this.length) {
      const c: string = this.script.charAt(this.pos);
      if (isStopQuote && c === '"') {
        break;
      }
      if (isStopBare) {
        if (c === ' ' || c === '\t' || c === '\r' || c === '\n' || c === ';') {
          break;
        }
      }
      if (c === '\\') {
        text += this.consumeEscape();
      } else if (c === '$') {
        const parsed: TclVarParseResult = this.parseVariablePart(startLine);
        if (parsed.name === null) {
          text += '$';
        } else {
          if (text.length > 0) {
            parts.push(new TclPart(TclInterpreter.KIND_TEXT, text, startLine));
            text = '';
          }
          parts.push(new TclPart(TclInterpreter.KIND_VAR, parsed.name, startLine));
        }
      } else if (c === '[') {
        const innerLine: number = this.line;
        const inner: string = this.extractBracketScript(startLine);
        if (text.length > 0) {
          parts.push(new TclPart(TclInterpreter.KIND_TEXT, text, startLine));
          text = '';
        }
        parts.push(new TclPart(TclInterpreter.KIND_CMD, inner, innerLine));
      } else {
        if (c === '\n') {
          this.line++;
        }
        text += c;
        this.pos++;
      }
    }
    if (text.length > 0) {
      parts.push(new TclPart(TclInterpreter.KIND_TEXT, text, startLine));
    }
    return parts;
  }

  private consumeEscape(): string {
    this.pos++;
    if (this.eof()) {
      return '\\';
    }
    const c: string = this.script.charAt(this.pos);
    this.pos++;
    if (c === '\n') {
      this.line++;
      while (this.pos < this.length &&
        (this.script.charAt(this.pos) === ' ' || this.script.charAt(this.pos) === '\t')) {
        this.pos++;
      }
      return ' ';
    }
    return TclInterpreter.unescapeChar(c);
  }

  private parseVariablePart(atLine: number): TclVarParseResult {
    const startPos: number = this.pos;
    this.pos++;
    if (this.eof()) {
      this.pos = startPos + 1;
      return new TclVarParseResult(null);
    }
    let name: string = '';
    if (this.peek() === '{') {
      this.pos++;
      const nameStart: number = this.pos;
      while (this.pos < this.length && this.peek() !== '}') {
        if (this.peek() === '\n') {
          this.line++;
        }
        this.pos++;
      }
      if (this.eof()) {
        throw this.fail('missing close-brace for variable name', atLine);
      }
      name = this.script.substring(nameStart, this.pos);
      this.pos++;
    } else {
      const nameStart: number = this.pos;
      while (this.pos < this.length &&
        TclInterpreter.isVarNameChar(this.script.charAt(this.pos))) {
        this.pos++;
      }
      if (this.pos === nameStart) {
        this.pos = startPos + 1;
        return new TclVarParseResult(null);
      }
      name = this.script.substring(nameStart, this.pos);
    }
    return new TclVarParseResult(name);
  }

  private extractBracketScript(wordLine: number): string {
    this.pos++;
    const start: number = this.pos;
    let depth: number = 1;
    let braceDepth: number = 0;
    let inQuote: boolean = false;
    while (this.pos < this.length) {
      const ch: string = this.script.charAt(this.pos);
      if (ch === '\\') {
        if (this.pos + 1 < this.length) {
          if (this.script.charAt(this.pos + 1) === '\n') {
            this.line++;
          }
          this.pos += 2;
        } else {
          this.pos++;
        }
        continue;
      }
      if (braceDepth === 0 && ch === '"') {
        inQuote = !inQuote;
        this.pos++;
        continue;
      }
      if (!inQuote && ch === '{') {
        braceDepth++;
        this.pos++;
        continue;
      }
      if (!inQuote && ch === '}' && braceDepth > 0) {
        braceDepth--;
        this.pos++;
        continue;
      }
      if (braceDepth === 0 && ch === '[') {
        depth++;
        this.pos++;
        continue;
      }
      if (braceDepth === 0 && ch === ']') {
        depth--;
        this.pos++;
        if (depth === 0) {
          return this.script.substring(start, this.pos - 1);
        }
        continue;
      }
      if (ch === '\n') {
        this.line++;
      }
      this.pos++;
    }
    throw this.fail('missing close-bracket in command substitution', wordLine);
  }

  private static isWordDelimiter(c: string): boolean {
    return c === ' ' || c === '\t' || c === '\r' || c === '\n' || c === ';';
  }
}

class TclVarParseResult {
  readonly name: string | null;

  constructor(name: string | null) {
    this.name = name;
  }
}
