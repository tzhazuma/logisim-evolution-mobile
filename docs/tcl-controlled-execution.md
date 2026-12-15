# Tcl Controlled Execution Service

This document describes the bounded Tcl controlled execution API integrated into the
`TCL` library components (`TCL REDS console` and `TCL generic`) on both platforms:
Java (`HdlTclComponents.java`, backed by `TclInterpreter.java`) and ArkTS
(`HdlTclComponents.ets`, backed by `TclInterpreter.ets`).

The service is implemented entirely in-process and side-effect-free. It never spawns
`tclsh`, never reads script files, and never opens sockets or OS processes.

## Entry points

| Platform | File | Classes |
| --- | --- | --- |
| Java | `android/app/src/main/java/com/logisim/evolution/mobile/core/HdlTclComponents.java` | `TclExecutionService`, `TclExecutionResult`, `TclState`, `Definition` |
| ArkTS | `harmony/entry/src/main/ets/core/HdlTclComponents.ets` | `TclExecutionService`, `TclExecutionResult`, `TclComponentState`, `HdlTclDefinition`, `parseTclLogicValue` |

The bounded interpreter (`TclInterpreter.java` / `TclInterpreter.ets`) itself is reused
unchanged.

### Java

On `HdlTclComponents.TclState` (reachable through `Definition.tcl()`):

- `TclExecutionResult executeScript(String script)`
  - Runs `script` through a bounded `TclInterpreter`.
  - Injects current input port values (or `UNKNOWN` if the component has not yet been
    evaluated) as Tcl variables named after the ports, using binary four-state strings
    (`0`, `1`, `X`, `E`).
  - Preloads output port variables with the current output values; on success, reads
    each output variable back, parses it as a four-state logic string, updates
    `lastOutputs()`, clears `lastError()` and publishes the values on the result.
  - On failure, sets `lastError()` to the deterministic Tcl error, keeps the previous
    output values and returns a failed `TclExecutionResult`; no exception escapes into
    the simulator.
- `TclExecutionResult executeScript(String script, Map<String, Value> inputs)`
  - Same as above, but injects the supplied input values. Supplied ports use the given
    value; omitted input ports default to `UNKNOWN`.
- `TclExecutionResult executeLine(String line)`
  - Alias of `executeScript(String)` intended for Tcl REDS console line execution.
- `TclExecutionService executionService()`
  - Returns the underlying controlled service for direct interpreter access.
- `setExecutionVariable(name, value)` / `getExecutionVariable(name)` /
  `hasExecutionVariable(name)`
  - Persistent Tcl global variable access on the controlled interpreter.
- `executionHistory()` / `lastExecution()`
  - Bounded result history (ring of at most `TCL_EXEC_HISTORY_LIMIT` entries).

On `HdlTclComponents.Definition`:

- `boolean isTcl()`
- `TclExecutionResult executeTcl(String script)`
- `TclExecutionResult executeTcl(String script, Map<String, Value> inputs)`
  - Convenience wrappers around `TclState.executeScript`. Non-TCL definitions return a
    failed `TclExecutionResult` with `component is not a TCL component: ...`.
- `TclExecutionService tclExecutionService()` (null for non-TCL components)
- `setTclVariable(name, value)` / `getTclVariable(name)`

### ArkTS

On `TclComponentState` (reachable through `HdlTclDefinition.tclState()`, or via
`CircSimulationMapper`'s `tclState()` / `tclStateById()`):

- `TclExecutionResult executeScript(String script, Map<string, Value> | null = null)`
  - Same semantics as Java: input port variables are injected as four-state binary
    strings, output port variables are preloaded with current outputs and published
    back to `outputValues` on success. When `inputs` is `null`, the last evaluated
    component inputs are used (missing ports become `UNKNOWN`).
- `TclExecutionResult executeLine(String line)` — console-oriented alias.
- `TclExecutionService executionService()`, `executionHistory()`, `lastExecution()`,
  `setTclVariable()`, `getTclVariable()`, `hasTclVariable()`.
- `getControlledScript()` / `setControlledScript(String)`
  - The script executed automatically by the controlled service on each new clock tick
    when the local protocol service is active (`service === console`). It defaults to
    the component's `script` attribute. Setting an empty script disables tick-driven
    controlled execution.

On `HdlTclDefinition`:

- `tclState(): TclComponentState | null`
- `executeTcl(script, inputs = null): TclExecutionResult | null` (null for non-TCL)
- `setTclVariable(name, value)` / `getTclVariable(name)`

`parseTclLogicValue(raw, width)` is exported for callers that need the same
four-state logic-string decoding (`0`/`L`, `1`/`H`, `E`, otherwise `X`, with
`true`/`false` supported and `width` truncation/padding).

## Clock-triggered behavior

- `TCL REDS console` and `TCL generic` treat `sysclk_i` as their tick input when present.
  Inline `script` execution runs on a new tick (when `sysclk_i` changes, or on every
  evaluation if no `sysclk_i` port exists). Between ticks, outputs hold their previous
  values.
- In ArkTS, when the local protocol service is active and a non-empty script is present
  (`script` attribute or `setControlledScript`), the controlled service executes the
  script after the legacy protocol pass on each new tick, so results reflect the current
  input nets. When an explicit external `TclProtocolService` is installed, tick-driven
  controlled execution is skipped and the external service remains authoritative.
- A manual `executeScript`/`executeLine` call runs immediately (it does not require a
  clock edge) and publishes outputs directly.
- With no `script` attribute, no `setControlledScript` value, no external service and no
  manual call, behavior is unchanged: outputs stay `UNKNOWN` and no controlled history
  entries are created.

## Variable mapping

- Input ports -> Tcl variables: port name, value is the port width's binary four-state
  string (MSB first), e.g. width 4 value `0101` gives `$val_i == "0101"`.
- Output ports <- Tcl variables: assign the output port name in the script
  (`set y 1`, `set q 0101`, `set Val_A_sti 0000000000000110`). Values are parsed with the
  existing logic-string rules: missing high bits become `X`/`UNKNOWN`; `0`/`L` low,
  `1`/`H` high, `E` error, `true`/`false` set bit 0 and leave any wider high bits
  `UNKNOWN`.
- Variables and procedures defined by scripts persist across calls on the same component
  instance/execution service. Port variables are overwritten from ports on each
  execution.
- Explicit non-port variables can be seeded or inspected through the service's
  `setVariable` / `getVariable` / `hasVariable` (or the `setTcl*Variable` /
  `getTcl*Variable` convenience methods).

## Sandbox and limits

Both platforms use the same constants and defaults (exposed on `HdlTclComponents` in
Java and as exported constants in ArkTS):

| Limit | Constant | Default |
| --- | --- | --- |
| Commands/budget steps per `eval` | `TCL_EXEC_MAX_COMMANDS` / `TCL_CONTROLLED_MAX_COMMANDS` | 1000 |
| Recursion depth | `TCL_EXEC_MAX_RECURSION_DEPTH` / `TCL_CONTROLLED_MAX_RECURSION_DEPTH` | 32 |
| Captured `puts` output chars | `TCL_EXEC_MAX_OUTPUT_CHARS` / `TCL_CONTROLLED_MAX_OUTPUT_CHARS` | 16384 |
| Script length chars | `TCL_EXEC_MAX_SCRIPT_CHARS` / `TCL_CONTROLLED_MAX_SCRIPT_CHARS` | 65536 |
| History ring entries | `TCL_EXEC_HISTORY_LIMIT` / `TCL_CONTROLLED_HISTORY_LIMIT` | 32 |

- `TclInterpreter` rejects filesystem/process/network/time commands (`exec`, `open`,
  `socket`, `source`, `load`, `file`, `glob`, `cd`, `pwd`, `exit`, `after`, `clock`,
  `env`, `namespace`, `interp`, etc.) with a deterministic error.
- Infinite loops (`while {1} {incr x}`) terminate with
  `command budget exceeded (max 1000)`; runaway recursion terminates with
  `recursion depth limit exceeded (max 32)`; oversized `puts` output terminates with
  `output limit exceeded`; oversized scripts are rejected with
  `script length exceeds 65536 characters`.
- `TclExecutionService` also accepts custom budgets through its constructor:
  - Java: `new TclExecutionService(maxCommands, maxRecursionDepth, maxOutputChars[, historyLimit])`
  - ArkTS: `new TclExecutionService(maxCommands?, maxRecursionDepth?, maxOutputChars?, historyLimit?)`
- Result values, output and error strings are clipped to `maxOutputChars` (with a
  `...[truncated]` marker) and flagged by `truncated()` / `truncated`.
- Stored history is a bounded ring: the oldest entry is evicted when the limit is
  reached. Each entry keeps only a 160-character script preview plus the bounded
  value/output/error.
- Errors are returned as failed `TclExecutionResult` objects (`ok == false`,
  `error` set, `output` and `value` may contain partial output), set component
  `lastError`, and leave output values unchanged. `evaluate` catches service failures
  and continues returning held/current outputs; repeated evaluation after an error
  works normally and a later successful execution clears the controlled error.

## Compatibility

- Existing default behavior with no script/service/manual execution is preserved on
  both platforms (all TCL outputs remain `UNKNOWN`).
- Java's legacy `TclState.runRestricted(String)` / `TclRestrictedInterpreter` and the
  ArkTS `RestrictedTclConsole` / wire protocol / external `TclService` /
  `TclProtocolService` APIs remain available. Java synchronizes port variables into
  the legacy restricted interpreter so existing `runRestricted` behavior and the
  built-in `selfCheck()` keep working.
- Legacy inline scripts that rely on restricted-console-only commands not present in
  `TclInterpreter` (e.g. `force`, `examine`, `echo`, `run`, `info`) are no longer
  routed through the restricted interpreter when a component runs its inline `script`
  through the controlled service; use standard Tcl commands (`set`, `expr`, `puts`,
  `if`, `list`, etc.) or call `runRestricted` explicitly on Java.

## Limitations

- The interpreter is a bounded Tcl subset, not full Tcl: no channels/files/sockets,
  no `namespace`, `trace`, `uplevel`, `array`, `dict`, `switch`, `catch`, etc.
  See `TclInterpreter` for the supported command set.
- Variables are limited by the command budget, but individual string variables/results
  are not size-limited inside `TclInterpreter` during evaluation; only the returned
  value/output/error and `puts` output are bounded by the service/interpreter limits.
- The ArkTS inline `script` attribute is still also evaluated once by the legacy
  `RestrictedTclConsole` at construction for protocol compatibility; the controlled
  service provides the authoritative clock-tick output computation.
- `TclExecutionResult.outputs` on history entries created by the service directly does
  not include component port values; component-level returns (`executeScript`,
  `executeTcl`) and `lastOutputs`/`outputValues` carry the published port values.
