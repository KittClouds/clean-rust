# DRAGONFLY-REPRESENTATION-ECONOMICS-V01

**Phase:** DA-03 · **Directive:** DRAGONFLY-I-DA-01-V01 · **Campaign:** dragonfly-aho-v01
**Status:** Treatment-level measurement complete for the selected representation (R2). R2 is ported to `rust/dragonfly/crates/dragonfly-aho`; production-crate economics are in `DRAGONFLY-PRODUCTION-PORT-V01.md`. DA-04 integration is not yet done.

## 1. Scope and protocol

| Item | Value |
|---|---|
| Host | AMD Ryzen 7 5800X3D (8 cores, 16 threads), 31.9 GiB, Windows 11 Pro |
| Toolchain | `x86_64-pc-windows-msvc`, rustc 1.96.0, release profile |
| Primary reference | daachorse `=0.4.1`, `LeftmostLongest` via `leftmost_find_iter`, `Standard` via `find_overlapping_iter` |
| Additional reference | daachorse `=5.1.0` (commit `7e94aa16`), leftmost only |
| Inventories | Labelled synthetic Alex-shaped surfaces. No upstream or consumer lexicon. Seed `20261206` |
| Texts | 8,388,608 bytes per workload W0–W5 |
| Construction | Median of 5 release builds |
| Scans | Median of 7 after warm-up. One process at a time; nothing concurrent |
| Retained bytes | Capacity accounting for the packed engines (`Vec` capacity × element size, plus the struct). Daachorse: its own `heap_bytes()` |
| Peak heap | Counting global allocator, present in the bench binary only, reported above baseline |

Engines: **R0** kernel (DA-02 sparse reference), **R1** packed CSR, **R2** packed CSR plus dense rows for depth ≤ 2 (cap 16,384), **d04** and **d50** (daachorse references).

Authoritative chain: the final run at 1,000, 25,000 and 200,000 patterns. Receipts are `benchmarks/DA03-BENCH-1000-V01.json`, `benchmarks/DA03-BENCH-25000-V01.json` and `benchmarks/DA03-BENCH-200000-V01.json`. Every engine digest agrees with every other engine at every scale.

## 2. Construction

**25,000 patterns** (median of 5 builds)

| Engine | Median build (s) | Retained (B) | Retained ÷ d04 | Build ÷ d04 | Peak heap (B) | Allocation calls |
|---|---:|---:|---:|---:|---:|---:|
| R0 kernel | 0.0402 | 15,105,872 | 6.99 | 0.64 | 17,982,772 | 282,885 |
| R1 packed | 0.0375 | 4,053,664 | 1.88 | 0.60 | 19,980,734 | 142,998 |
| **R2 dense depth ≤ 2 (selected)** | 0.0402 | 4,165,280 | **1.93** | 0.64 | 19,980,734 | 142,999 |
| Daachorse 0.4.1 | 0.0630 | 2,159,944 | 1.00 | 1.00 | 26,773,376 | 140,570 |
| Daachorse 5.1.0 | 0.0518 | 2,325,472 | 1.08 | 0.82 | 34,426,208 | 177,892 |

**200,000 patterns** (median of 5 builds)

| Engine | Median build (s) | Retained (B) | Retained ÷ d04 | Build ÷ d04 | Peak heap (B) |
|---|---:|---:|---:|---:|---:|
| R0 kernel | 0.7062 | 119,383,856 | 7.11 | 0.80 | 142,246,836 |
| R1 packed | 0.7372 | 31,481,614 | 1.88 | 0.84 | 156,754,728 |
| **R2 dense depth ≤ 2 (selected)** | 0.7488 | 31,593,230 | **1.88** | 0.85 | 156,754,728 |
| Daachorse 0.4.1 | 0.8794 | 16,784,904 | 1.00 | 1.00 | 210,925,544 |
| Daachorse 5.1.0 | 0.6508 | 17,647,360 | 1.05 | 0.74 | 273,884,544 |

**T-BUILD** (200,000 patterns, median of 5, ≤ 2.0 s): R2 measures 0.7488 s. **PASS.**

## 3. Retained memory: the accounting

The selected layout stores these per-unit costs:

- **State record: 20 bytes.** Depth (2), head length (2), head identifier (4), failure target (4), start of outgoing edges (4), dictionary link (4).
- **Edge: 5 bytes.** Label (1) and destination (4), flat and sorted within each state.
- **Dense row (R2 only): 1,024 bytes** (256 × `u32`). There are 109 dense rows at both scales (the depth ≤ 2 states: 1 + 18 + 90). R2 − R1 is therefore 111,616 bytes at both scales.

**Check at 25,000 patterns.** The lexical geometry has 162,141 states and 162,140 edges. 162,141 × 20 = 3,242,820 and 162,140 × 5 = 810,700. Two items complete the sum exactly. The `states` vector holds one extra 16-byte sentinel record, which closes the last state's edge range. The `Packed` struct is 128 bytes. 3,242,820 + 16 + 810,700 + 128 = 4,053,664, which is the reported R1 figure. At 200,000 patterns (1,259,259 states, 1,259,258 edges) the same accounting gives 31,481,614, also exact.

**How the per-state cost moved.** Attempt 1 (ring arbitration) had 18 bytes per state and no head, at 1.73× d04. Attempt 2 added the head (head length and identifier, +6 bytes), which pushed memory to 2.18×. The final layout removes the separate terminal array (−4 bytes) because terminality is derivable: a state is terminal exactly when its head length equals its depth (`own_id`, `packed.rs`). The result is 20 bytes per state. Negative ledger entries N-01 to N-05 record the sequence.

**T-MEM** (≤ 2.0× Daachorse 0.4.1, retained bytes): R2 is 1.93× at 25,000 and 1.88× at 200,000. **PASS.** R0 is 6.99× and 7.11×, which fails.

## 4. Scan economics (leftmost-longest, non-overlapping)

**25,000 patterns** (median of 7; ratio = time ÷ d04 leftmost time)

| Workload | d04 (s) | R0 (s, ratio) | R1 (s, ratio) | R2 (s, ratio) | d50 (s, ratio) |
|---|---:|---:|---:|---:|---:|
| W0 ordinary lexical | 0.1190 | 0.3898 (3.28×) | 0.3149 (2.65×) | **0.1955 (1.64×)** | 0.1151 (0.97×) |
| W1 sparse irrelevant | 0.0721 | 0.2087 (2.89×) | 0.1762 (2.44×) | **0.0285 (0.40×)** | 0.0126 (0.17×) |
| W2 dense output | 0.1069 | 0.5176 (4.84×) | 0.3426 (3.21×) | **0.2817 (2.64×)** | 0.1018 (0.95×) |
| W3 shared prefix | 0.0747 | 0.2499 (3.35×) | 0.1981 (2.65×) | **0.0726 (0.97×)** | 0.0722 (0.97×) |
| W4 multilingual | 0.1117 | 0.4164 (3.73×) | 0.3190 (2.86×) | **0.2247 (2.01×)** | 0.1139 (1.02×) |
| W5 adversarial repeats | 0.0310 | 4.4125 (142.5×) | 0.1627 (5.25×) | **0.1611 (5.20×)** | 0.0317 (1.02×) |

**200,000 patterns** (median of 7)

| Workload | d04 (s) | R0 (ratio) | R1 (ratio) | R2 (ratio) | d50 (ratio) |
|---|---:|---:|---:|---:|---:|
| W0 | 0.2569 | 0.8560 (3.33×) | 0.5397 (2.10×) | **0.4285 (1.67×)** | 0.1783 (0.69×) |
| W1 | 0.0723 | 0.2133 (2.95×) | 0.1790 (2.48×) | **0.0318 (0.44×)** | 0.0126 (0.17×) |
| W2 | 0.2652 | 1.0234 (3.86×) | 0.7290 (2.75×) | **0.6197 (2.34×)** | 0.1683 (0.63×) |
| W3 | 0.1182 | 0.3714 (3.14×) | 0.2793 (2.36×) | **0.1792 (1.52×)** | 0.1193 (1.01×) |
| W4 | 0.1772 | 0.6280 (3.54×) | 0.4240 (2.39×) | **0.3755 (2.12×)** | 0.1743 (0.98×) |
| W5 | 0.0334 | 4.6630 (139.7×) | 0.1933 (5.79×) | **0.1883 (5.64×)** | 0.0333 (1.00×) |

**T-SCAN** (W0 and W2 at 25,000 patterns, ≤ 2.0× d04): W0 1.64× **PASS**; W2 2.64× **FAIL**. The W2 miss is analysed in `DRAGONFLY-SCAN-FRONTIER-V01.md`, and it is recorded as a SCOPED result under envelope §3.

**R2 against R1.** R2 is at least as fast as R1 on all six workloads at both scales. At 25,000 patterns the speed-up is W0 1.61×, W1 6.2×, W2 1.22×, W3 2.7×, W4 1.42× and W5 1.01×. Those speed-ups cost 111,616 bytes (2.75% at 25,000; 0.35% at 200,000). The construction medians differ by 7% at 25,000 and 2% at 200,000, within run-to-run spread.

## 5. Overlapping delivery (not gated)

Overlapping delivers every occurrence in contract order (end ascending, then length descending). Ratios are against d04 `Standard`.

| Workload | 25,000: R2 (ratio) | 200,000: R2 (ratio) |
|---|---:|---:|
| W0 | 0.2477 s (1.81×) | 0.4939 s (1.80×) |
| W1 | 0.0480 s (0.70×) | 0.0596 s (0.81×) |
| W2 | 0.3537 s (2.12×) | 0.8548 s (2.34×) |
| W3 | 0.0865 s (1.15×) | 0.2028 s (1.70×) |
| W4 | 0.3438 s (2.20×) | 0.4909 s (1.98×) |
| W5 | 4.8765 s (1.81×) | 5.3448 s (2.04×) |

Overlapping is output-volume bound. W5 produces 764,307,859 occurrences at 25,000 patterns and 774,716,101 at 200,000. Overlapping is reported, not gated.

## 6. What the economics show

- **Selected representation:** R2. It is the fastest packed treatment on every leftmost workload at both scales, at a memory cost of 0.35% (200,000 patterns) to 2.75% (25,000 patterns) over R1.
- **Memory:** R1 and R2 both sit inside the T-MEM bound. R0 does not.
- **Construction:** R2 builds in 0.04 s at 25,000 and 0.75 s at 200,000. Both are within T-BUILD. The rebuild cost is an input to DA-05's delta disposition and T-LIFE.
- **Scan:** R2 is within 2.0× of Daachorse 0.4.1 on W0, W1 and W3 at both scales. It misses on W2 (2.64× at 25,000, 2.34× at 200,000), W4 (2.01× and 2.12×) and W5 (5.20× and 5.64×). Only W0 and W2 at 25,000 are gated (T-SCAN); the other misses are reported.
- **Daachorse 5.1.0** is faster on several leftmost workloads. Its superiority in those workloads is a valid result under directive §35; it is not a Dragonfly defect to hide.

## 7. Reproduction

```powershell
cd "C:\code land\clean-rust\experiments\dragonfly-aho-v01\treatments"
cargo run --release --bin da03_parity
cargo run --release --bin da03_bench -- 25000
cargo run --release --bin da03_bench -- 200000
cargo run --release --bin da03_geometry
```

Run one benchmark at a time. Nothing else should load the machine during timing.

## 8. Source

Selected layout and arbitration: `treatments/src/packed.rs` (`Packed`, `State`, `Info`, `own_id`, `leftmost_longest`, `overlapping`, `build`). Harnesses: `treatments/src/bin/da03_parity.rs`, `da03_bench.rs`, `da03_geometry.rs`, and the diagnostic `da03_work.rs`.
