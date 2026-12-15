# Upstream `.circ` regression (Java + ArkTS cores)

## Corpus

The upstream reference checkout (`logisim-evolution`, commit `0fbe8f3`) contains only **2** real `.circ` files at this revision (`git rev-list --all --objects` confirms no deleted `.circ` fixtures in history):

| Source | Files | Notes |
| --- | --- | --- |
| Upstream `src/test/resources/fpga/` | 2 | `splitter-same-source.circ`, `splitter-unconnected-bits.circ` (real upstream issue reproducers, include XML comments) |
| Mobile `shared/examples/*.circ` | 12 | Existing real `.circ` regression projects: arithmetic, clock, floating-point, gates, half-adder, memory-demo, PLA, plexers, splitter-same-source/unconnected-bits, subcircuit-half-adder, wiring |
| Mobile `android/build/migrated-main.circ` | 1 | Existing migrated half-adder project fixture (used because the upstream checkout has no richer example corpus) |

**Total: 15 circuits.** Selection criteria: every `.circ` present in the upstream checkout, all existing `.circ` regression examples in the mobile repo, plus one migrated-project fixture. No TTL `.circ` fixture exists in either repo at this revision, so TTL is not represented in this corpus.

## Harness

Built in a temporary directory outside the repo and deleted after the run:

- **Java**: compiled all non-Android-dependent `core` Java sources with the DevEco JBR 25 `javac`. `CircXmlReader` uses `android.util.Xml`; because `android.jar` is a stub, a tiny `android.util.Xml` shim backed by kxml2 (`kxml2-2.3.0.jar`) was supplied in the temp harness. Ran `CircXmlReader.read` -> `CircXmlWriter.write` -> re-read/re-write, `CircSimulationMapper.map`, `SubcircuitExpander.expand`, and `Simulator.simulate` with three input patterns (all-zero, all-one, alternating per pin/bit).
- **ArkTS**: transpiled all `harmony/entry/src/main/ets/core/*.ets` with DevEco Studio's bundled TypeScript 6 (`plugins/codelinter/node_modules/typescript/lib/typescript.js`) to CommonJS and ran under Node v26.12.1. Ran `CircXmlReader.read` -> `CircXmlWriter.write` -> re-read/re-write, `CircuitSimulationMapper.mapProject`, `ExpandedProjectMapper.mapProject`, and `Simulator.run` with the same input patterns.
- **Round-trip checks**: write idempotence, structural equality before/after re-read, and byte-level comparison of Java-written vs ArkTS-written XML.
- **Unknown XML check**: a temporary copy of upstream `splitter-same-source.circ` augmented with prologue/trailing comments, extra project/circuit/component/wire attributes, `<main>` children, `<toolbar>`, `<options>`, unknown circuit child after wires, and a trailing project-level element.
- **Strict type check**: TypeScript `strict: true, noEmit` over copies of the ArkTS core; modified files had **0** diagnostics.

## Before / after results

Baseline before fixes:

- Java: 15/15 read + idempotent + structurally stable round-trip; direct `map` 14/15 (1 expected unsupported: subcircuit instance `HalfAdder`); `expand` 15/15 simulated.
- ArkTS: 15/15 read + idempotent round-trip, but **comments were dropped** (e.g. upstream `splitter-same-source.circ` lost its header comment) and unknown elements were **reordered** relative to known nodes. On the unknown-XML fixture Java and ArkTS output diverged (comments missing, `<afterProject>` moved before `<circuit>`, circuit custom child moved before components, trailing comment dropped).
- ArkTS `ExpandedProjectMapper` diverged from Java on flat circuits using pull resistors or splitters: `wiring-regression.circ` expand gave `R=X,U=X` instead of `R=0,U=1`; `splitter-unconnected-bits.circ` expand gave `y=0E/1E` instead of `00/10/11` (net semantics lost when flattening rebuilt plain `Net`s).
- Direct mapping/simulation values otherwise matched except formatting (see below).

After fixes:

- Both platforms: **15/15** parse and write idempotently and structurally stably; **15/15** Java-written and ArkTS-written XML are **byte-identical**, including the unknown-XML fixture.
- Direct map: **14/15** pass on both platforms; **1/15** unsupported on both (`subcircuit-half-adder.circ` main `Top` contains an unresolved subcircuit instance; direct mapper rejects it by design, expansion handles it).
- Subcircuit expansion: **15/15** map + simulate on both platforms, with the value parity notes below.
- Per-feature coverage in the corpus: Wiring (Pin, Splitter incl. unconnected bits/same source, Tunnel, Pull Resistor, Bit Extender, Clock, Ground), Gates (AND/XOR/XNOR/Buffer/Controlled Buffer/Controlled Inverter/Parity/PLA), Plexers (Priority Encoder, Bit Selector), Arithmetic (Multiplier), FPArithmetic (FPConstant, FPAdder), Memory (RAM), Subcircuit (HalfAdder). TTL/memory-mapping variants beyond RAM are not exercised by available `.circ` fixtures.

## Bugs fixed (owned core files)

1. **ArkTS XML model/reader/writer lost comments and reordered unknown XML**  
   Files: `harmony/entry/src/main/ets/core/CircProject.ets`, `CircXmlReader.ets`, `CircXmlWriter.ets`.
   - Added optional ordered document metadata: `CircProject.parts`, `prologue`, `epilogue`, `CircCircuit.parts`, `CircComponent.parts` (existing `preservedElements`/`extraAttributes` APIs remain populated for compatibility).
   - Parser now records comments/CDATA in `orderedChildren` and captures top-level prologue/epilogue comments.
   - Writer replays original document order for libraries/main/circuits/preserved nodes, circuit attributes/components/wires/preserved nodes, and component attributes/preserved nodes, while appending any newly added entries not present in the recorded parts (so edits that append libraries/circuits/components still serialize).
   - Result: exact byte-for-byte match with Java writer on all 15 corpus files and the unknown-XML fixture.

2. **ArkTS `SubcircuitExpander` dropped pull and splitter net specialization on flat circuits**  
   File: `harmony/entry/src/main/ets/core/SubcircuitExpander.ets`.
   - Added a direct-mapping fast path when the root circuit contains no subcircuit instances, returning the mapper's `PulledNet` / `SplitterNet` nets unchanged (while still populating `ExpandedCircuit` metadata, root slots, pins/probes, and mapping sources).
   - Result: `ExpandedProjectMapper` now matches direct mapping and Java expansion for wiring/splitter fixtures. Circuits that actually contain subcircuit instances still flatten through the raw-net rebuild path; pull/splitter specialization inside flattened subcircuits remains a documented limitation.

## Findings not fixed (out of owned scope / intentional)

- **Java `Simulator` source-ordering bug on combinational feedback** (`mobile-migrated-main.circ`): Java returns `S=E` for the all-zero input case, ArkTS returns `S=0` (and both return `E` for all-one). Both mappers produce identical nets/drivers/sinks; the divergence is in `android/.../core/Simulator.java`: the first batch evaluates non-source components from initial unknown nets before input-pin sources commit, so the XOR feedback gate emits `E` which conflicts with the pin's `0`. ArkTS `Simulator.run` pre-evaluates source components before the first batch. Per file-ownership instructions `Simulator.java` was not modified; the minimal follow-up is to evaluate source components before the first batch in Java.
- **`Value.toString()` formatting**: Java groups binary digits in 4-bit groups with spaces; ArkTS emits contiguous binary digits. Bit values are identical; affects only string comparison/display.
- **`ExpandedProjectMapper` root-slot placeholder**: for `subcircuit-half-adder.circ` ArkTS adapted result keeps an inert placeholder component for the dropped subcircuit root slot (`componentCount` 7 vs Java 6). Output values match; this is the documented root-index alignment behavior of `ExpandedProjectMapper.ets`.
- **Non-owned clone helpers** (`CircProjectMerger.ets`, `CircEditHistory.ets`, `WireEdit.ets`) do not copy the new optional `parts`/`prologue`/`epilogue` fields; direct reader/writer round-trips preserve order/comments, but after merge/edit operations the writer falls back to the legacy bucket ordering (comments in preserved buckets are still emitted, order may reset). Those files were outside this task's ownership and were left untouched.

## Remaining unsupported categories

- Direct `CircSimulationMapper` mapping of subcircuit instances (`mapProject`/`map` rejects them; use `SubcircuitExpander`/`ExpandedProjectMapper`).
- ArkTS flattened subcircuit results still rebuild plain `Net`s, so `PulledNet`/`SplitterNet` semantics inside actual subcircuit instances are not preserved.
- Custom / FPGA (Holy Cross) circuit appearances in subcircuit expansion are rejected explicitly.
- No TTL `.circ` corpus fixture available in the upstream checkout or mobile repo at this revision; TTL compatibility was not exercised by this regression.
- Full end-to-end upstream feature/oscillation semantics for combinational loops pending the Java `Simulator` source-ordering fix noted above.
