# Large-circuit canvas drawing and Chronogram/log performance

Scope: Android `core/SignalTrace.java`, `ChronogramActivity.java`, `CircDocumentView.java`;
Harmony `core/SignalTrace.ets`, `core/ChronogramModel.ets`, `view/ChronogramPanel.ets`,
`view/CircDocumentPanel.ets`. No Gradle/hvigor builds were run and no simulator/device cores or
build configuration files were changed.

## 1. Trace storage and trimming

### Java (`core/SignalTrace.java`)

- Replaced the unbounded-growth `ArrayList<Sample>` with a fixed-capacity ring buffer
  (`MAX_SAMPLES = 10_000`) plus a `TreeMap<Integer, ArrayDeque<Sample>>` per-net index.
- `record()` no longer calls `samples.remove(0)` (O(n) shift) on every sample once full; eviction
  advances the ring head and removes the oldest sample from its net deque in O(1) amortized.
- Same-time overwrite still scans only the trailing same-time block and replaces the sample in
  place, updating the per-net deque tail; last-value-wins semantics are unchanged.
- `history(netId)` iterates only that net's deque instead of scanning all samples;
  `timeRange()`, `size()`, `isEmpty()` are O(1); `netIds()` is built from the sorted map keys;
  `toCsv()` walks the ring in logical order. Public APIs, null/backwards-time errors, and result
  ordering are unchanged.
- `clear()` releases ring references.

### Harmony (`core/SignalTrace.ets`)

- Global samples now live in a lazily-grown ring buffer; per-net histories are arrays with a head
  offset plus amortized compaction instead of `Array.shift()` per sample/per net.
- `record()` evicts via ring head/index head instead of `samples.shift()` / `list.shift()`.
- Added read-only accessors that avoid copying the full history:
  `historyCount(netId)`, `historyAt(netId, position)`, `lastIndexAtOrBefore(netId, tick)`,
  and `valueAtTick(netId, tick)` (binary search). Existing `history()` still returns a fresh copy
  and `netIds()/timeRange()/toCsv()/size()/clear()` keep their original semantics (including the
  CSV trailing newline).
- `ChronogramModel.traceValueAtTick()` now delegates to `trace.valueAtTick()` instead of copying
  the net history on every call. `valueAtTick(history[], tick)`, `rebuildTraceHistory()` and
  `buildChronogramCsv()` keep their signatures and output.

## 2. Android Chronogram view (`ChronogramActivity.java`)

- `drawWave()` previously walked the retained history from index 0 to find the first sample at or
  before the viewport start on every frame/row. It now binary-searches for the last sample with
  `time <= viewStartTick`, preserving the carried-forward segment and clipping limits.
- Precomputed `Signal.displayName` (`name [width]`) once instead of concatenating it per frame.
- Replaced the linear substring-shrinking label truncation loop with a binary-search `ellipsize()`
  helper used for signal labels and the empty-state message. Output is visually equivalent for
  normal widths (same concatenated `prefix + "…"` measurement).

## 3. Android circuit canvas (`CircDocumentView.java`)

- Added a per-circuit `RenderCache`:
  - `CircuitAppearance.read(circuit)` is parsed once per circuit instead of every frame; this also
    removes the per-component linear `State.pin(i)` lookup (previously O(components × pins) per
    frame, plus `extraChildren()` list allocation inside `read`).
  - Precomputed pin-flag/output-flag arrays, base labels, and pin label overrides.
  - Per-component label string cache keyed by the effective value (invalidated when render
    preferences change), so pan/zoom frames do not rebuild `"label=0x.."` strings.
- `buildRenderState()` reuses a single `RenderState` instance, a reusable `RectF` for marquee,
  and a reusable one-element drag index array; `componentBounds` writes into a reusable `RectF`
  instead of allocating a `RectF` per component per frame (previously allocated twice per
  component between `drawScene` and `drawComponent`).
- Interactive `onDraw` computes the world-space viewport and skips offscreen wires and components
  (generous 260-world-unit margin so labels/pin boxes are never clipped). Export rendering uses
  its own `RenderCache` and `cull = false`, so export bounds/bitmap output is unaffected.
  Selection, diagnostic wires, drag previews, pending wire start, marquee, and labels keep the
  same drawing logic for visible elements.
- Export snapshot still rasterizes on its own `Paint`/state with no shared mutable cache.

## 4. Harmony views

### `view/CircDocumentPanel.ets`

- `redraw()` computes the world-space viewport from pan/zoom/canvas size and passes it to
  `drawWires`/`drawComponents`. Offscreen wires (bbox check with stroke margin) and components
  (conservative type/size extent) are skipped. Export (`buildExportCanvas`) passes `null` to
  disable culling, preserving full-circuit output.
- Wire color lookup now caches `valueColor(value.toBinaryString())` per net id keyed by the
  immutable `SimulationResult` instance (`wireColorCache`/`wireColorSim`, cleared when a new
  result is applied). Previously every wire converted its net value to a binary string every
  frame even when many wires shared the same net.
- No ArkTS state fields were added or mutated in draw helpers; all new fields are plain private
  non-reactive caches.

### `view/ChronogramPanel.ets`

- `drawRowWave()` no longer calls `trace.history(row.traceId)` (full array copy) for every row on
  every redraw. It queries `historyCount`, binary-searches the first relevant position with
  `lastIndexAtOrBefore(row.traceId, startTick)`, and walks via `historyAt`.
- `currentVisibleIndices()` iterates `rows`/`selectedFlags` directly and normalizes the filter
  once instead of building a label array and normalizing the filter per row every frame.

## Benchmarks (temporary harnesses, deleted after runs)

Environment: Windows, DevEco JBR `javac`/`java` (core subset compiled directly; no Gradle), Node
v26.12.1 running TypeScript-transpiled (`typescript.transpileModule`) ArkTS core files. Medians
over repeated trials after warmup.

### Java

| Test | Before | After | Speedup |
| --- | ---: | ---: | ---: |
| `SignalTrace.record` 25,000 samples, 10k cap (old `ArrayList.remove(0)` vs ring) | 14.76 ms | 1.04 ms | 14.25× |
| `history(net)` × 2,000 on 10k-cap trace (500 samples/net) | 34.88 ms | 5.24 ms | 6.66× |
| `ChronogramView.drawWave` start-index search, 10k history, view near tail, 20k scans (linear vs binary) | 344.85 ms | 2.53 ms | 136.3× |
| Synthetic circuit: 8,400 components (incl. 400 pins) + 8,400 wires; metadata/iteration + bounds pass, baseline no cull vs cached metadata + viewport cull (viewport 1280×800) | 2.885 ms/frame (would draw 8,400 comps) | 1.140 ms/frame (draws 217 comps, 2.6%) | 2.5× |

The synthetic circuit number excludes Canvas rasterization cost; actual frame savings are larger
because 8,400 component draw calls (two rounded rects + text + circle each) and 8,400 wire draws
are avoided. Java `SignalTrace` correctness harness compared old vs new over 16,000 random
operations crossing the 10k cap (same-time overwrite, eviction, `netIds`, `history`, `timeRange`,
`toCsv`, error messages) — all passed.

### ArkTS / Node

| Test | Before | After | Speedup |
| --- | ---: | ---: | ---: |
| `SignalTrace.record` 25,000 samples, default 10k cap | 3.39 ms | 2.51 ms | 1.35× |
| `SignalTrace.record` 100,000 samples, 50k cap (crosses eviction threshold) | 616.91 ms | 6.69 ms | 92.22× |
| `history(net)` × 2,000, 50k cap (~2.5k/net) | 4.32 ms | 4.36 ms | parity (still O(history) copy by API contract) |
| `traceValueAtTick` × 5,000 (old history copy + binary search vs direct binary search) | 2.49 ms | 0.40 ms | 6.29× |

ArkTS correctness harness compared old replica vs new for capacities `1,2,3,5,16,17,64,100,10000`
with random overwrites/evictions (`size`, `netIds`, per-net `history`, `timeRange`, `toCsv`,
`historyCount`/`historyAt`/`lastIndexAtOrBefore`/`valueAtTick`), plus `traceValueAtTick`,
`rebuildTraceHistory`, and `buildChronogramCsv` helpers — all passed.

Expected Harmony UI impact: `drawRowWave()` allocates 0 per-row history arrays instead of one full
copy per visible row per frame and scans only samples visible/needed from the viewport window;
`CircDocumentPanel` avoids per-frame per-wire binary-string conversions and skips offscreen
draw calls (large circuits panned/zoomed in) — no on-device ArkUI frame timing was measured.

## Verification performed

- Java core subset compiled with DevEco JBR `javac` and exercised by the temporary correctness +
  benchmark harnesses above.
- ArkTS `Value.ets`, `SignalTrace.ets`, `ChronogramModel.ets` transpiled with the bundled
  TypeScript compiler and exercised by the temporary Node harness above.
- `CircDocumentView.java` compiled against temporary minimal Android stubs to catch Java
  syntax/type errors in the modified drawing/caching/culling code.
- No Gradle or hvigor build was run (per task constraint). `ChronogramActivity.java` and the two
  ArkUI `.ets` view files were reviewed via diff; they were not compiled against the platform SDK.

## Remaining limits

- Canvas text rendering still requires Java/ArkTS strings for visible labels and bus values;
  `value.toHexString()` / `toBinaryString()` allocations for visible elements remain (cached for
  wire colors on Harmony and component labels on Java, not for every visible bus segment label).
- Java viewport culling uses a fixed 260-world-unit margin; a label wider than that at the very
  edge could theoretically be skipped while its component box is offscreen, though typical labels
  fit comfortably. Export disables culling entirely.
- Harmony `SignalTrace.history()` intentionally still returns a copy to preserve API semantics;
  callers that need per-frame access should use `historyCount`/`historyAt`/`valueAtTick`.
- Harmony ring capacity can be large in unlimited mode (`traceCapacityFor`), but storage now grows
  lazily as samples arrive up to the capacity bound.
- On-device rendering/frame-rate measurements and full SDK compilation were not run in this
  environment.
