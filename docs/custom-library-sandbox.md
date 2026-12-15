# External Tools and Custom Library Sandbox Policy

This document describes the external-tool workbench, deterministic script
generation, and the custom-library policy implemented on Android and
HarmonyOS.

## Core services

Both platforms expose the same responsibilities under
`com.logisim.evolution.mobile.core` / `entry/src/main/ets/core`:

- `ExternalToolService` — reads and updates the three tool paths through the
  existing `PreferencesStore` APIs (`pref_vhdl_sim_path`, `pref_yosys_path`,
  `pref_fpga_tools_path`; key names are unchanged), validates paths, and builds
  deterministic script descriptors.
- `CustomLibraryPolicy` — validates custom-library manifests and entry paths
  for future declarative custom-library support.

No new dependencies are required. No external process is spawned and no JAR or
class file is loaded by these services.

## Tool path validation

`ExternalToolService.validatePath` / `validatePath()` performs deterministic,
side-effect-free checks:

1. Trim input; empty/whitespace-only is `EMPTY`.
2. Require an absolute local path syntax (`/...`, `C:\...`/`C:/...`, or UNC
   `\\server\share`), reject `://`, control characters, path length > 4096,
   and any `..` segment (`INVALID_SYNTAX`).
3. Guarded existence check:
   - Android: `java.io.File.exists()` / `isDirectory()` / `canExecute()`,
     yielding `NOT_FOUND`, `DIRECTORY`, `NOT_EXECUTABLE`, or `AVAILABLE`.
   - HarmonyOS: `fileIo.accessSync()` inside try/catch; an existing path is
     marked `NOT_EXECUTABLE` because the mobile sandbox cannot grant external
     execution and the app will never execute it.
4. Availability text explains that mobile only prepares/exports scripts even
   when a path is available.

Updating paths calls the existing `PreferencesStore` setters
(`setVhdlSimulatorPath`, `setYosysPath`, `setFpgaToolsPath`) and re-validates.

## Deterministic script generation

All generated content is plain deterministic text and contains placeholders
only; nothing auto-executes or accesses the network.

### Yosys (`.ys`)

Input: Verilog source and fallback top name. The service extracts the first
`module <name>` identifier when present, sanitizes identifiers safely
(`[A-Za-z_][A-Za-z0-9_]*`, max 64 chars), and generates `yosys_<top>.ys`:

```text
read_verilog <top>.v
hierarchy -check -top <top>
proc
opt
synth -top <top>
stat
write_json <top>.json
```

Command preview: `<configured yosys path or "yosys"> -s yosys_<top>.ys`.

### VHDL simulator / ModelSim–Questa (`vsim`, `.tcl`)

Input: top/entity name and VHDL file name (default `<top>.vhd`), generating
`questa_<top>.tcl`:

```tcl
if {[file exists work]} { file delete -force work }
vlib work
vmap work work
vcom -2008 <top>.vhd
vsim -c <top> -do "run -all; quit -f"
```

Command preview: `<configured vsim path or "vsim"> -c -do questa_<top>.tcl`.

A source-based overload/helper extracts `entity <name> is` from VHDL text for
future use.

### FPGA tools (Vivado / Quartus placeholders)

- Vivado (`buildVivadoScript`, `buildFpgaDescriptor` with `VIVADO`):
  generates `vivado_<top>.tcl` containing `read_verilog <top>.v`,
  `read_xdc <top>.xdc`, `synth_design -top $top -part <part>` (default
  `xc7a35tcpg236-1`), `opt_design`, `place_design`, `route_design`,
  timing report and `write_bitstream`. A companion `<top>.xdc` constraints
  placeholder is generated (`buildVivadoConstraints`). Command preview:
  `<configured FPGA path or "vivado"> -mode batch -source vivado_<top>.tcl`.
- Quartus (`buildQuartusScript`, `buildFpgaDescriptor` with `QUARTUS`):
  generates `quartus_<top>.tcl` containing `project_new`, `VERILOG_FILE`,
  `SDC_FILE`, `TOP_LEVEL_ENTITY`, and `execute_module` map/fit/asm steps,
  plus companion `<top>.sdc` placeholder. Command preview:
  `<configured FPGA path or "quartus_sh"> -t quartus_<top>.tcl`.

Users must add real top-level HDL files and edit the constraint placeholders
before running these scripts on a desktop toolchain.

## Mobile execution limits and sandbox notes

- Android and HarmonyOS mobile apps cannot spawn arbitrary external executables
  (Yosys, vsim/Questa, Vivado, Quartus, etc.). The workbench only saves paths
  and generates/copies/exports scripts via SAF (`ACTION_CREATE_DOCUMENT`) or
  HarmonyOS `DocumentViewPicker`.
- `EXTERNAL_EXECUTION_SUPPORTED` is `false`; `ExternalToolService` exposes
  `isExternalExecutionSupported()`, `isJarLoadingAllowed()`, and
  `describeSandboxPolicy()` / `sandboxPolicyLines()` for UI and documentation.
- Prepared paths and scripts are intended for export to a desktop toolchain or
  a future controlled service with explicit execution permissions. Any future
  execution service must re-validate paths and run under its own sandbox.

## Custom library policy

`CustomLibraryPolicy` treats custom libraries strictly as declarative data.
`JAR_LOADING_ALLOWED_BY_DEFAULT` is `false`; no JAR/class loading API exists in
the app. The policy is enforced by deterministic validation:

### Manifest schema

A manifest is a JSON object with required fields `id`, `name`, `version`,
`entries` (optional `schemaVersion` must be numeric `1`):

```json
{
  "schemaVersion": 1,
  "id": "my-lib",
  "name": "My Custom Library",
  "version": "1.0.0",
  "entries": ["lib/adder.circ", "docs/readme.md"]
}
```

Deterministic checks:

- `id`: `[a-z][a-z0-9._-]{1,63}`, no `..`.
- `name`: trimmed non-empty, max 100 chars, no control characters or path
  separators.
- `version`: numeric dotted form `N(.N){0,3}`, max 32 chars.
- `entries`: non-empty array of strings, max 256 items, no duplicates.
- Malformed JSON, wrong field types, unknown/duplicate keys, or trailing data
  are rejected by the strict manifest reader/JSON parser.

### Entry path rules

Each entry must be a safe relative path (max 200 chars):

- Reject absolute paths, leading `/` or `\`, backslashes, `:`/drive/scheme
  prefixes, control characters, empty segments, `.`/`..` traversal, and any
  segment outside `[A-Za-z0-9._-]+`.
- Reject executable/JAR/archive extensions (`.jar`, `.class`, `.dex`, `.apk`,
  `.so`, `.dll`, `.dylib`, `.jnilib`, `.exe`, `.bat`, `.cmd`, `.com`, `.msi`,
  `.ps1`, `.sh`, `.app`, `.war`, `.ear`, `.zip`, `.py`, `.rb`).
- Allowlist only declarative data extensions: `.circ`, `.json`, `.xml`, `.txt`,
  `.md`, `.csv`, `.png`, `.svg`, `.vhd`, `.vhdl`, `.v`, `.sv`, `.hex`.
- Optional byte-prefix check (`validateEntryBytes` /
  `hasRejectedBinarySignature`) rejects ZIP/JAR (`PK\x03\x04`, `PK\x05\x06`),
  Java class (`CAFEBABE`), ELF, PE/MZ, and Mach-O magic numbers even if an
  entry is renamed.

### Library preservation

Custom library descriptors are validated and may be preserved as JSON data
(declarative entries only); no descriptor is unpacked into executable content
and no classloader integration is provided.

## UI entry points

- Android: `ExternalToolsActivity` + `res/layout/activity_external_tools.xml`
  + `res/values/strings_external_tools.xml`; entry button `外部工具` in
  `MainActivity` / `activity_main.xml`; registered in `AndroidManifest.xml`.
- HarmonyOS: `view/ExternalToolsPanel.ets`, entry chip `外部工具` in
  `pages/Index.ets`.

Both workbenches provide:

- Three path fields loaded from and saved to `PreferencesStore`, availability
  status lines, and refresh.
- A Verilog source editor and top-name field.
- Generate / copy / save actions for Yosys, Vivado, and Questa scripts.
  Copy includes companion constraint content; save writes the previewed script
  text (main script plus companion section) through the platform document
  picker.
- Script preview with command preview, companion constraint placeholder, and
  notes.
- A concise sandbox/limitations note consistent with this document.
