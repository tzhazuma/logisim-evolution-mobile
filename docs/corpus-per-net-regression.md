# Unified per-net result regression (Java + ArkTS cores)

## Scope and corpus

Corpus used by this run (**15 files**, **18 circuit cases**) covers every `.circ` fixture available in the mobile repo and the upstream reference checkout:

| Source | Files | Circuit cases | Notes |
| --- | --- | --- | --- |
| `shared/examples/*.circ` | 12 | 15 | arithmetic, clock, floating-point, gates, half-adder, memory-demo, PLA (+Negation), plexers (Priority +BitSelector), splitter-same-source, splitter-unconnected-bits, subcircuit-half-adder (HalfAdder +Top), wiring |
| `android/build/migrated-main.circ` | 1 | 1 | migrated half-adder fixture |
| Upstream `logisim-evolution/src/test/resources/fpga/*.circ` | 2 | 2 | upstream copies of `splitter-same-source.circ` and `splitter-unconnected-bits.circ` (different XML wrappers from mobile copies, same circuit names) |

Total input/step comparisons: **358** (all 18 circuit cases mapped, expanded and simulated on both platforms).

## Harness

Temporary headless harnesses were created outside the repo in `_corpus_harness/` and deleted after the run:

- **Java**: compiled all non-Android-dependent `core` Java sources with DevEco JBR `javac` plus a minimal `android.util.Xml` shim backed by kxml2 (`kxml2-2.3.0.jar`). For every circuit case: `CircXmlReader.read` → `SubcircuitExpander.expand(project, circuitName)` (fallback `CircSimulationMapper.map`) → set input pins via `MappingResult.setPin` → `new Simulator(mapping.nets(), mapping.components()).simulate()`; for circuits with Clock/POR and no input pins, `TimedSimulation.setTime(t, t)` for `t = 0..11`. Values read through `MappingResult.read(result, id)` and encoded as contiguous MSB→LSB 4-state bit strings via `Value.toBinaryString()`.
- **ArkTS**: transpiled all `harmony/entry/src/main/ets/core/*.ets` (86 files, 0 transpile diagnostic files) with DevEco's bundled TypeScript to CommonJS and ran under Node v26.12.1. For every circuit case: `CircXmlReader.read` → `ExpandedProjectMapper.mapProject(project, circuitName)` (fallback `CircuitSimulationMapper.mapProject`) → drive `PinBinding.setState` → `new Simulator(mapping.nets, mapping.nodes()).run()`; for Clock/POR circuits `TimedSimulation.setTime(t, t)` for `t = 0..11`. Output pin/probe values were read from the mapped output component's port net (`result.values.get(port.netId)`), encoded with `Value.toBinaryString()`.

Stimulus is deterministic and identical on both sides:

- `totalInputBits <= 8`: exhaustive all `2^N` combinations. Inputs are packed LSB-first in mapping input-pin order.
- `totalInputBits > 8`: 0, all-ones, alternating `0xAA`/`0x55`, walking-one and walking-zero patterns (up to 16 bits each).
- Clock/POR circuits with no input pins: 12 time steps `t=0..11`, `ticks = millis = t`.
- Combinational circuits with no input pins: one fixed-point simulation step.

## Per-net parity results

Every circuit case matched between Java and ArkTS on status, output-pin/probe key list and every step value (`0/1/X/E` bits). **18/18 PASS, 0 mismatches, 0 crashes** across **358/358 step comparisons**.

| Circuit case | Input pins | Steps | Output keys | Java vs ArkTS |
| --- | --- | ---: | --- | --- |
| `shared/examples/arithmetic-regression.circ :: Arithmetic` | A(4), B(4) | 256 | M | PASS |
| `shared/examples/clock-regression.circ :: Clock` | — | 12 (t=0..11) | C | PASS |
| `shared/examples/floating-point-regression.circ :: FloatingPoint` | — | 1 | A, B, S, E | PASS |
| `shared/examples/gates-regression.circ :: Gates` | A, B | 4 | XNOR, O, E, BUF, CB, CI | PASS |
| `shared/examples/half-adder.circ :: HalfAdder` | A, B | 4 | S, C | PASS |
| `shared/examples/memory-demo.circ :: MemoryDemo` | — | 1 | — | PASS |
| `shared/examples/pla-regression.circ :: PLA` | A(2) | 4 | P | PASS |
| `shared/examples/pla-regression.circ :: Negation` | A, B | 4 | N | PASS |
| `shared/examples/plexers-regression.circ :: Priority` | A, B, EN | 8 | P, EO, GS | PASS |
| `shared/examples/plexers-regression.circ :: BitSelector` | D(4), S | 32 | B | PASS |
| `shared/examples/splitter-same-source.circ :: main` | x(2) | 4 | y | PASS |
| `shared/examples/splitter-unconnected-bits.circ :: main` | x(2) | 4 | y | PASS |
| `shared/examples/subcircuit-half-adder.circ :: HalfAdder` | A, B | 4 | S, C | PASS |
| `shared/examples/subcircuit-half-adder.circ :: Top` | A, B | 4 | S, C | PASS |
| `shared/examples/wiring-regression.circ :: Wiring` | A(2) | 4 | E, T, R, U | PASS |
| `android/build/migrated-main.circ :: main` | A, B | 4 | S, C | PASS |
| upstream `splitter-same-source.circ :: main` | x(2) | 4 | y | PASS |
| upstream `splitter-unconnected-bits.circ :: main` | x(2) | 4 | y | PASS |

## Expected-value sanity checks

All academic/functional assertions below passed on both platforms (0 failures):

- **Half adder** (`half-adder.circ`, `subcircuit-half-adder.circ :: HalfAdder/Top`): matches `shared/examples/half-adder-test.vec` (`00→S0 C0`, `01→S1 C0`, `10→S1 C0`, `11→S0 C1`).
- **4-bit Multiplier** (`Arithmetic`): `M == (A * B) & 0xF` for all 256 combinations.
- **Floating point** (`FloatingPoint`): `1.5` = `0x3FC00000`, `2.25` = `0x40010000`, sum `3.75` = `0x40700000`, error `E=0`.
- **PLA** (`PLA`): truth table matches the project table `00→00, 01→10, 10→10, 11→01` for all 4 inputs.
- **Negation** (`Negation`): `N == !A & B` for all 4 combinations.
- **Gates** (`Gates`): XNOR, odd/even parity, buffer, controlled buffer and controlled inverter match Boolean intent (disabled controlled outputs are `X`).
- **BitSelector** (`BitSelector`): `B == (S == 0 ? D[1:0] : D[3:2])` for all 32 combinations.
- **Priority Encoder** (`Priority`): disabled (`EN=0`) gives `P=0, EO=0, GS=0`; enabled with no active input gives `P=X, EO=1, GS=0`; enabled with inputs gives highest priority index and `GS=1, EO=0`, matching the documented disabled/undefined behavior in `PlexerComponents`.
- **Wiring** (`Wiring`): sign-extended `Bit Extender`, matching `Tunnel`, pull-down `R=0`, pull-up `U=1`.
- **Clock** (`Clock`): `C` toggles every tick with `highDuration=1, lowDuration=1, phaseOffset=0`.
- **Splitter fixtures**: same-source reproducer gives `y = x[1]`; unconnected-bits reproducer produces fully defined, distinct `00/01/11/10` outputs for all four 2-bit inputs (no `X/E`).
- **`migrated-main.circ`**: parity PASS, but the fixture is **not** a valid half adder on either platform (`in=2/3` yield `S=E, C=E`). Its `S` wire `(96,145)-(620,145)` passes directly through input pin `A` at `(156,145)`, so the XOR output and input pin drive the same net and conflict. Both mappers agree on this topology; the file itself has the overlapping wire (same condition previously described as combinational feedback in `docs/upstream-circ-regression.md`). No mapper/simulator change was made for this fixture.

## Bugs fixed

**None in owned core files during this run.** All 18 circuit cases already produced identical Java/ArkTS per-net results, and all expected-value checks passed; no genuine cross-platform or component discrepancy was found to fix. The previous Java `Simulator` source-ordering divergence noted in `docs/upstream-circ-regression.md` is no longer reproducible: current `Simulator.java` already evaluates source components before the first batch ("matching ArkTS"), and both platforms return the same all-zero `S=0` result on `migrated-main.circ`.

## Limitations and skipped/unsupported cases

- `memory-demo.circ` has no input pins/output pins/probes; it is verified for mapping, expansion, net/component counts and a clean simulation step, but no functional RAM access sequence is exercised by the `.circ` corpus.
- No `.circ` corpus fixture contains sequential components with input pins (flip-flops, registers, counters), POR, TTL components, or probes; probes are supported by the harness but not present in any corpus file. Sequential/time behavior is covered only by the `Clock` circuit (12 timed steps).
- `migrated-main.circ` is functionally malformed due to the overlapping wire described above; it contributes parity coverage only, not a half-adder correctness check.
- Unsupported-feature skips: none of the 18 cases crashed or required skipping. Direct mapping of unresolved subcircuits remains intentionally unsupported by `CircuitSimulationMapper`; harnesses use expansion (`SubcircuitExpander` / `ExpandedProjectMapper`) for all cases, which successfully maps `subcircuit-half-adder.circ :: Top`.
- Temporary harness directory `_corpus_harness/` was removed after collecting results; no files outside `docs/corpus-per-net-regression.md` were added or modified by this regression.
