# Simulator correctness and performance report

Scope: Java/ArkTS `Simulator` cores, related `Net` hot-path lookups, and read-only inspection of
Chronogram/logging bounds. No UI, `ComponentNode`, `EventQueue`, `WiringStateComponents`,
`SimulationOptions`, or build configuration files were changed.

## Bugs fixed

1. **Java `Simulator` source-ordering bug on combinational feedback**
   - Reproduced with a temporary harness using the exact `migrated-main.circ` mapped topology
     (net 0 merges input pin `A` with XOR output `SUM` and feeds the XOR/AND inputs).
   - Before: Java produced `S=E` for `A=0,B=0` (and `E` for every input combination) because the
     first batch evaluated the XOR feedback gate from initial unknown nets before source pins
     committed.
   - After: Java pre-evaluates all source components (zero input ports) in deterministic sorted-id
     order before the first batch and schedules their changed driven nets at the same initial tick,
     matching ArkTS. Both platforms now produce:
     - `A=0,B=0` → `S=0, C=0` (2 iterations)
     - `A=1,B=0` → `S=1, C=0` (2 iterations)
     - `A=0,B=1` → `S=E, C=E` (3 iterations)
     - `A=1,B=1` → `S=E, C=E` (3 iterations)
2. **ArkTS redundant net re-queue on unchanged resolved value**
   - `Simulator.ets` previously offered a net whenever an output changed, even when resolving the
     net against all driven values still equaled the already-committed net value. This created
     queue churn and a cross-platform discrepancy: with `simlimit=1` on the fixture, Java reported
     oscillating net `[2]` while ArkTS reported `[0,2]`.
   - After: ArkTS checks `resolved.equals(values[netIdx])` before offering (mirroring Java's
     schedule check). `simlimit=1` now reports `[2]` on both platforms.
   - Example parity run (all `shared/examples/*.circ`, baseline vs optimized ArkTS): values,
     `limitExceeded`, and oscillating nets are identical everywhere; `memory-demo.circ` and
     `splitter-same-source.circ` settle in 1 batch instead of 2 after removing the no-op re-queue.

## Optimizations implemented

### Java (`Simulator.java`, `Net.java`)

- Constructor precomputes dense net indices, component arrays in insertion order, input net
  indices per port, flat output port indices, precomputed `componentId:port` keys, driven-net index
  lists, deduplicated sink-component lists per net, and deterministic source order.
- `simulate()` no longer allocates per-batch `LinkedHashSet`s, per-eval `LinkedHashMap` endpoint
  lookups, `TreeSet` pending nets, or string endpoint keys: it uses dense arrays, generation
  stamps, and reusable touched/affected/changed buffers. Pending state is a `boolean[]`; event
  identity checks use a dense `CircuitEvent[]`.
- Source pre-evaluation is evaluated as a group and schedules changed driven nets once per touched
  net (same simultaneity as batch evaluation).
- `Net.resolve` caches driver `componentId:portId` key strings at construction and has single-driver
  and zero-driver fast paths, preserving `NIL`-neutral combine and width fitting semantics.

### ArkTS (`Simulator.ets`, `Net.ets`)

- Components are sorted once by id at construction and assigned dense sorted indices; input port
  widths/net indices, flat output keys/net ids/net indices/delays, sink component indices per net,
  and source order are precomputed.
- `run()`/`processBatch()` use dense arrays and generation stamps instead of per-batch
  `Set<string>`/`string[]` sorting; affected components are collected by sorted index and sorted
  with in-place insertion sort only when needed.
- `evaluateComponent()` avoids `componentId:portId` string concatenation and repeated
  `node.inputWidth/outputCount` validation calls per evaluation; `net.getSinks()` is not called in
  the batch loop.
- Avoids redundant queue offers when resolved value is unchanged (see bug 2).
- `Net.resolve` caches driver key strings and has zero/single-driver fast paths.

### Unchanged

- `EventQueue`, `WiringStateComponents` (Clock/POR), `ComponentNode`, `SimulationOptions`,
  `Value`, and public `Simulator`/`Net` APIs and validation error messages.
- `SimulationOptions`: `simlimit` (including limit exceeded/oscillating reporting),
  `undefinedPolicy` (`propagate`/`zero`/`one`/`error`), `deterministicRandom`, `randomSeed`, and
  `memStartUnknown` parsing/round-trip/validation verified unchanged in the temporary harness.

## Benchmarks (temporary harness, deleted after runs)

Environment: Windows, DevEco JBR `javac`/`java` (Java core subset compiled directly; no
Gradle/hvigor), Node v26.12.1 running TypeScript-transpiled ArkTS core. Same circuit topologies on
both platforms. Each sample creates a fresh `Simulator` and runs one `simulate()`/`run()`;
reported values are medians over repeated trials after warmup.

Circuits:
- `adder4`: 4-bit ripple-carry adder (drawing sources, XOR/AND/OR gates, output sinks).
- `ripple-counter8`: 8-stage sequential D flip-flop chain with clock source and output buffers.
- `ram-rw-loop`: three linked 16×8 RAM stages (address/data/write-enable sources, read/write loop,
  feedback XOR, output sink).
- `gates-480`: 12 layers × 40 gates (480 two-input XOR/AND gates + 40 sources + 40 sinks).
- `deep-oscillator-50`: stateful toggle feedback through a 50-buffer chain, oscillating to the
  default 1000-batch limit.

### Java (median ms per run; lower is better)

| Circuit | Before ms | After ms | Speedup | Iterations before→after |
| --- | ---: | ---: | ---: | ---: |
| adder4 | 0.1441 | 0.0511 | 2.82× | 9→8 |
| ripple-counter8 | 0.0515 | 0.0403 | 1.28× | 3→10 |
| ram-rw-loop | 0.0280 | 0.0150 | 1.87× | 6→5 |
| gates-480 | 2.0786 | 1.1135 | 1.87× | 14→13 |
| deep-oscillator-50 | 1.0082 | 0.2337 | 4.31× | 1000→1000 |

Notes: `ripple-counter8` performs more batches after the source pre-evaluation fix (the stateful
flip-flops now see clock/source values in batch 1 like ArkTS); throughput per ms still improved
(58.3 → 248.0 iters/ms). Other iteration changes are the intended source pre-evaluation parity fix
and no-op schedule removal.

### ArkTS (median ms per run; lower is better)

| Circuit | Before ms | After ms | Speedup | Iterations before→after |
| --- | ---: | ---: | ---: | ---: |
| adder4 | 0.0876 | 0.0767 | 1.14× | 8→8 |
| ripple-counter8 | 0.0695 | 0.0581 | 1.20× | 10→10 |
| ram-rw-loop | 0.0279 | 0.0228 | 1.22× | 5→5 |
| gates-480 | 2.3260 | 1.4970 | 1.55× | 13→13 |
| deep-oscillator-50 | 0.9357 | 0.3458 | 2.71× | 1000→1000 |

Small-circuit timings are noisy at this scale; the large gate circuit, oscillator, and Java
allocations show the consistent gains above.

## Verification performed

- Java: compiled modified core subset + temporary harness with DevEco JBR `javac`; feedback fixture
  regression passed for all four input combinations, `simlimit=1`, all four undefined policies,
  option attribute round-trip/defaults/validation (`options_ok=true`).
- ArkTS: transpiled all core `.ets` files with DevEco bundled TypeScript to CommonJS and ran fixture
  regression + options + benchmark under Node; strict `tsc --noEmit --strict` over modified
  `Simulator.ets`/`Net.ets` reported 0 diagnostics.
- Baseline-vs-optimized ArkTS values compared on all mappable `shared/examples/*.circ` files
  (`subcircuit-half-adder.circ` skipped because direct mapping rejects unresolved subcircuits):
  all compared values identical.
- No Gradle or hvigor build was run.

## Chronogram / logging inspection (not modified; outside owned files)

- `SignalTrace` is bounded in memory on both platforms (Java `MAX_SAMPLES = 10_000`; ArkTS capacity
  parameter default 10_000, with `ChronogramOptions.MAX_HISTORY_LIMIT` tied to it). No unbounded
  sample growth was found.
- CPU-scaling risks (not memory growth):
  - Java `SignalTrace.record` uses `ArrayList.remove(0)` once at capacity, an O(n) shift per
    retained sample, and `history(netId)` scans all samples O(n).
  - ArkTS `SignalTrace.trim` uses `Array.shift()` on the global list and per-net list (O(n), plus
    Map delete/recreate); `findInBlock` scans the trailing same-tick block.
  - Java `ChronogramActivity.recordSnapshotLocked` keeps separate per-net `histories` lists and
    stops recording when `trace.size() >= MAX_SAMPLES`; with `UNLIMITED_HISTORY = 0`,
    `trimHistories` is a no-op and recording effectively freezes at 10k total samples instead of
    retaining a rolling window, while `trimHistories`/`rebuildTrace` also merge/sort full lists.
- `CircHistoryLog`/`CircEditHistory` undo/redo stacks are bounded (`MAX_ENTRIES = 100`). No
  unbounded log-file/list growth was found in the inspected logging helper cores.
- Safe future follow-up (would require editing non-owned `SignalTrace`/Chronogram files, public API
  unchanged): replace head removal with a ring buffer/deque plus per-net index, and align Java
  unlimited-history handling with ArkTS capacity calculation.

## Limitations

- Benchmarks are synthetic micro-benchmarks of the simulator core, not end-to-end UI drawing/log
  performance; device timing (Android/HarmonyOS) was not measured.
- Java `ComponentNode.Evaluator` still requires a `Map<String, Value>` per evaluation; the core
  API was preserved rather than caching mutable input maps across evaluations (would rely on
  evaluator purity beyond its documented contract in a stronger way).
- Java and ArkTS `Simulator` validation/error behavior was kept; no changes were made to
  `EventQueue` batching, `ComponentNode`, or UI-level Chronogram views.
