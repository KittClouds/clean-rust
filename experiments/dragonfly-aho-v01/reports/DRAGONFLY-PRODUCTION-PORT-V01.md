# DRAGONFLY-PRODUCTION-PORT-V01

**Phase:** DA-03 · **Directive:** DRAGONFLY-I-DA-01-V01 · **Campaign:** dragonfly-aho-v01
**Purpose:** Record the port of the selected treatment R2 into the production kernel (`rust/dragonfly/crates/dragonfly-aho`), its verification, and the production-crate economics. This closes residual R-03 of `DRAGONFLY-TREATMENT-SELECTION-V01.md`.

Times are local, 2026-12-06. Ratios are against Daachorse 0.4.1 measured in the same run.

## 1. What changed in the production crate

- The DA-02 sparse reference (R0) is replaced by R2: breadth-first state numbering; one 16-byte record per state (depth, head length, head identifier, failure target, edge start); flat sorted edge arrays; a dictionary array for overlapping delivery; dense 256-entry rows for the breadth-first prefix of depth at most two (cap 16,384, not binding).
- Leftmost-longest arbitration is the head-restart rule with depth-bounded finalization, as verified in the treatment crate. Scans need no storage; `Scratch` is retained as an empty, API-compatible type.
- Terminality is derived from the head (a state is terminal exactly when its head length equals its depth). There is no separate terminal array.
- Public API is unchanged: `Limits`, `Pattern`, `BuildError`, `Match`, `Control`, `Budget`, `StopReason`, `Completion`, `ScanReport`, `ScanError`, `Stats`, `Scratch`, `Automaton::{build, stats, overlapping, leftmost_longest, collect_overlapping, collect_leftmost, verify_structure}`.
- **One new refusal:** patterns longer than 65,535 bytes are refused with `PatternTooLong`, whatever the caller's limits say, because depth and head length are stored as `u16`. The default envelope (256 bytes) is unaffected.
- Fault hooks 1 to 7 (feature `fault-injection`, verification only) are mapped onto the new paths. Fault 1 (failure links to root) is applied before the dense rows and heads are derived, so it is visible on every path. Faults 2 and 3 apply to the leftmost head as well as the overlapping outputs.
- `verify_structure` is reimplemented for the new layout. It checks breadth-first order, edge ordering, depth, terminals, failure and dictionary links, heads and every dense row against the sparse transition.

## 2. Verification

| Check | Command or instrument | Result |
|---|---|---|
| Unit tests (13) | `cargo test -p dragonfly-aho` (workspace `rust/dragonfly`) | 13 passed |
| Unit tests with faults | `cargo test -p dragonfly-aho --features fault-injection` | 13 passed |
| Clippy, all targets, warnings denied | `cargo clippy -p dragonfly-aho --all-targets -- -D warnings`, with and without `fault-injection` | clean |
| Formatting | `cargo fmt -p dragonfly-aho -- --check` | clean |
| Kernel parity | `experiments/dragonfly-aho-v01/harness`: `da02_parity` | pass=true; 10,040 automata; stream mismatches 0; structure checks 10,040, failures 0; refusal failures 0; budget checks 9,306, failures 0; cancel checks 9,306, failures 0; empty inventory ok |
| Fault sensitivity | `da02_fault <mode>` (feature `faults`), modes 1 to 7 | all seven detected |

The parity receipt (`receipts/DRAGONFLY-SEMANTIC-PARITY-RECEIPTS-V01.json`) and the construction-invariant receipt are byte-identical to their committed versions.

**Fault failure counts, before and after the port** (the counts sum the failures across the overlapping and leftmost checks):

| Mode | Fault | Before (R0) | After (R2) |
|---|---|---:|---:|
| 1 | all failure links to root | 21,970 | 23,184 |
| 2 | missing terminal output | 30,848 | 31,056 |
| 3 | missing suffix output | 14,690 | 11,384 |
| 4 | incorrect start (+1) | 18,612 | 18,612 |
| 5 | incorrect exclusive end (+1) | 18,612 | 18,612 |
| 6 | incorrect identifier (+1) | 18,612 | 18,612 |
| 7 | shortest candidate in leftmost mode | 5,983 | 5,983 |

Modes 1 to 3 change because their detectors now run against the new leftmost and dense paths. Every mode remains detected. Refreshed receipts: `receipts/DRAGONFLY-KERNEL-FAULT-{1,2,3}-V01.json`. Modes 4 to 7 are unchanged in content.

## 3. Production-crate economics

Harness: `treatments/src/bin/da03_prod.rs`, run in release, one process, nothing concurrent. Text: 8,388,608 bytes per workload. Leftmost and overlapping scans: median of seven after one warm-up. Construction: median of five builds. Every kernel scan is checked against Daachorse 0.4.1 (leftmost `LeftmostLongest`, overlapping `Standard`) by count and digest; all 12 comparisons per scale agree.

**Construction and memory**

| Scale | Kernel median build (s) | Kernel retained (B) | Daachorse 0.4.1 retained (B) | Retained ratio | Allocation calls per steady leftmost scan |
|---|---:|---:|---:|---:|---:|
| 25,000 | 0.0408 | 4,165,304 | 2,159,944 | **1.928** | 0 (kernel), 0 (Daachorse) |
| 200,000 | 0.6180 | 31,593,254 | 16,784,904 | **1.882** | 0 (kernel), 0 (Daachorse) |

The kernel's retained bytes are 24 bytes above the treatment R2 figure at each scale (the `Stats` accounting includes the struct). T-BUILD (≤ 2.0 s at 200,000) and T-MEM (≤ 2.0×) pass. T-ALLOC passes: zero allocation calls per steady-state leftmost scan.

**Leftmost-longest scans, 25,000 patterns** (kernel and Daachorse in seconds, same run)

| Workload | Kernel (s) | Daachorse 0.4.1 (s) | Ratio |
|---|---:|---:|---:|
| W0 ordinary lexical | 0.1761 | 0.1035 | 1.70 |
| W1 sparse irrelevant | 0.0257 | 0.0680 | 0.38 |
| W2 dense output | 0.2805 | 0.1019 | 2.75 |
| W3 shared prefix | 0.0752 | 0.0739 | 1.02 |
| W4 multilingual | 0.2205 | 0.1132 | 1.95 |
| W5 adversarial repeats | 0.1552 | 0.0284 | 5.46 |

**Leftmost-longest scans, 200,000 patterns**

| Workload | Kernel (s) | Daachorse 0.4.1 (s) | Ratio |
|---|---:|---:|---:|
| W0 | 0.3718 | 0.1720 | 2.16 |
| W1 | 0.0225 | 0.0611 | 0.37 |
| W2 | 0.5611 | 0.1610 | 3.49 |
| W3 | 0.1610 | 0.0975 | 1.65 |
| W4 | 0.4220 | 0.1905 | 2.21 |
| W5 | 0.1859 | 0.0302 | 6.15 |

**Overlapping (not gated), 25,000 patterns:** W0 1.74×, W2 2.18×, W5 2.24× against Daachorse `Standard`. Overlapping remains output-volume bound (R-02).

**Reference variance between sessions.** The kernel's absolute times in this run agree with the treatment R2 chain within about 10%, or are faster (25,000 W0 0.1761 s against 0.1955 s; 25,000 W2 0.2805 s against 0.2817 s; 200,000 W0 0.3718 s against 0.4285 s; 200,000 W2 0.5611 s against 0.6197 s). The Daachorse 0.4.1 leftmost times in this run are lower than in the earlier chain (25,000 W0 0.1035 s against 0.1190 s; 200,000 W2 0.1610 s against 0.2652 s). The 200,000 ratios are therefore not comparable across sessions. Within a single run they are. This report uses the within-run ratios.

## 4. Gate status for the production crate

| Gate | Requirement | Result |
|---|---|---|
| T-COR | 0 mismatches vs oracle and Daachorse | **PASS** for the crate harness (10,040 automata, 0 mismatches) and all bench digests |
| T-BUILD | ≤ 2.0 s at 200,000, median of 5 | **PASS** (0.618 s) |
| T-MEM | ≤ 2.0× Daachorse 0.4.1 retained | **PASS** (1.928× at 25,000; 1.882× at 200,000) |
| T-SCAN | W0 and W2 at 25,000, ≤ 2.0× | W0 **PASS** (1.70×); W2 **FAIL** (2.75×), SCOPED as before (residual R-01) |
| T-ALLOC | 0 allocations per steady W0 scan | **PASS** |
| T-REF | One refusal test per limit | Covered by unit tests: empty, duplicate, reserved identifier, pattern length, pattern count, total pattern bytes, state limit, input limit, and the 65,535-byte depth cap. Formal closure at DA-06 |
| T-ORD, T-CONC, T-REUSE, T-LIFE, T-CONSUMER | Not applicable to DA-03 | DA-04 to DA-06 |

## 5. Residuals

- **R-03 (production port):** closed by this port.
- **R-01 (W2 leftmost, T-SCAN):** open. The production kernel measures 2.75× at 25,000 and the treatment measured 2.64×. The disposition (SCOPED, or R3 admission) is decided at DA-06.
- **R-02 (overlapping not gated):** unchanged.
- **R-04 and R-05:** unchanged.

## 6. Source and reproduction

- Kernel: `rust/dragonfly/crates/dragonfly-aho/src/lib.rs`
- Parity and fault harnesses: `experiments/dragonfly-aho-v01/harness/src/bin/da02_parity.rs`, `da02_fault.rs`
- Production benchmark: `experiments/dragonfly-aho-v01/treatments/src/bin/da03_prod.rs`; receipts `benchmarks/DA03-PROD-KERNEL-{25000,200000}-V01.json`

```powershell
cd "C:\code land\clean-rust\rust\dragonfly"
cargo test -p dragonfly-aho
cargo test -p dragonfly-aho --features fault-injection
cargo clippy -p dragonfly-aho --all-targets -- -D warnings

cd "C:\code land\clean-rust\experiments\dragonfly-aho-v01\harness"
cargo run --release --bin da02_parity
cargo run --release --features faults --bin da02_fault -- 1

cd "C:\code land\clean-rust\experiments\dragonfly-aho-v01\treatments"
cargo run --release --bin da03_prod -- 25000
cargo run --release --bin da03_prod -- 200000
```

Run one benchmark at a time. Nothing else should load the machine during timing.
