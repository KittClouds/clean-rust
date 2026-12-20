# DRAGONFLY-SCAN-FRONTIER-V01

**Phase:** DA-03 · **Directive:** DRAGONFLY-I-DA-01-V01 · **Campaign:** dragonfly-aho-v01
**Scope:** Scan speed of the selected representation (R2) against Daachorse, with the W2 gap analysed. Source numbers: `benchmarks/DA03-BENCH-{25000,200000}-V01.json`, the diagnostic `treatments/src/bin/da03_work.rs`, and `receipts/DRAGONFLY-STATE-GEOMETRY-ATLAS-V01.json`.

## 1. Gate T-SCAN

Envelope §3: matched semantics (leftmost-longest, non-overlapping), W0 and W2 at 25,000 patterns, median of 7, ≤ 2.0 × Daachorse 0.4.1 time.

| Workload | Daachorse 0.4.1 (s) | R2 selected (s) | Ratio | Result |
|---|---:|---:|---:|---|
| W0 ordinary lexical | 0.1190 | 0.1955 | 1.64× | **PASS** |
| W2 dense output | 0.1069 | 0.2817 | 2.64× | **FAIL** |

The secondary `leftmost_materialized` variant (matches written to a buffer) gives W0 1.88× (0.2122 s against 0.1131 s) and W2 2.79× (0.2832 s against 0.1016 s). The primary measure above is the one the envelope names.

**Disposition.** T-SCAN is not met for W2. The envelope (§3) makes a T-SCAN miss a recorded SCOPED result, not a silent pass. The mechanism is analysed below. The correction loop (directive §68) ran four design corrections on the arbitration and layout; the negative ledger records each one.

## 2. Frontier across workloads (R2 against Daachorse 0.4.1, leftmost)

| Workload | 25,000 patterns | 200,000 patterns | Character |
|---|---:|---:|---|
| W0 ordinary lexical | 1.64× | 1.67× | Matches every ~4 bytes; filler between surfaces |
| W1 sparse irrelevant | 0.40× | 0.44× | Almost no matches; the dense prefix dominates |
| W2 dense output | **2.64×** | 2.34× | 1.43M matches at 25k; abutting surfaces; overlapping starts |
| W3 shared prefix | 0.97× | 1.52× | Matches sparse; deep partial matches share prefixes |
| W4 multilingual | 2.01× | 2.12× | Multi-byte UTF-8; wide fan-out |
| W5 adversarial repeats | 5.20× | 5.64× | Repeated characters; state depth up to 251 |

Only W0 and W2 at 25,000 are gated. The other rows are reported.

## 3. Why W2 misses

Three mechanisms were measured or derived. The diagnostic `da03_work` counts automaton steps for a leftmost scan; the per-step cost divides the final R2 scan time by those steps. The step counts come from the same leftmost algorithm as the final build, which did not change after this diagnostic ran (only the terminal-array removal changed, and that does not affect leftmost).

| Workload (25k, R2) | Steps per byte | Restart re-read share | Time per step (ns) |
|---|---:|---:|---:|
| W0 | 1.498 | 50% | 15.6 |
| W1 | 1.000 | 0% | 3.4 |
| W2 | 1.257 | **26%** | **26.7** |
| W3 | 1.017 | 2% | 8.5 |
| W4 | 1.331 | 33% | 20.1 |
| W5 | 1.009 | 1% | 19.0 |

**(a) Restart re-read is real, but it is not the whole gap.** After each emitted match the scan restarts at the match end and re-reads the bytes that open partial matches still cover. W2 re-reads 26% of its steps. If re-reading were removed and the per-step cost were unchanged, W2 would fall from 2.64× to about 2.10×, which still misses (estimate: 2.64 ÷ 1.257).

**(b) Per-step cost is the larger factor.** W2 costs 26.7 ns per step, against 15.6 ns on W0. The W2 text reaches every one of the 162,141 states in the lexical automaton at 25,000 patterns. The top 10% of states take 58% of W2's visits (W0: 94%). The dense rows, which cover depth ≤ 2, serve only 20.7% of W2's visits (W0: 44%). So most of W2's steps go through the sparse path: a binary search over edge labels and failure-link hops, over a structure of 4.2 MB at 25,000 patterns (R2 retained).

**(c) A deeper dense prefix is excluded by the memory bound.** Depth ≤ 3 holds 1,888 states (1 + 18 + 90 + 1,779). Dense rows for the 1,779 depth-3 states would add 1,821,696 bytes. R2 retained would rise from 4,165,280 to 5,986,976 bytes, which is 2.77× Daachorse 0.4.1 and violates T-MEM (≤ 2.0×). This is arithmetic on the measured depth histogram, not a measured run.

**Conclusion.** The residual W2 gap sits in the sparse path of the selected layout: 2.64× Daachorse 0.4.1 on this inventory, with the dense prefix unable to grow inside the memory bound. Closing it would need a different representation for the sparse path, such as the R3 double-array option in directive §29. The measurements do not establish that R3 would close it; that remains to be tested. That is recorded as residual R-01 in `DRAGONFLY-TREATMENT-SELECTION-V01.md`.

## 4. Overlapping frontier (not gated)

Overlapping delivers every occurrence (the contract order). Ratios are against Daachorse 0.4.1 `Standard`.

| Workload | 25,000 patterns | 200,000 patterns |
|---|---:|---:|
| W0 | 1.81× | 1.80× |
| W1 | 0.70× | 0.81× |
| W2 | 2.12× | 2.34× |
| W3 | 1.15× | 1.70× |
| W4 | 2.20× | 1.98× |
| W5 | 1.81× | 2.04× |

Overlapping is output-volume bound. W5 produces 764,307,859 occurrences at 25,000 patterns and 774,716,101 at 200,000. Each occurrence is delivered through the dictionary chain, so cost tracks output count.

## 5. What the frontier does not show

- Scan gates at scales other than 25,000 are not part of T-SCAN, but the 200,000-pattern row above is reported for transparency.
- These figures are for synthetic inventories and texts (labelled, §1 of the economics report). They are not a claim about consumer lexicons. DA-04 Alex and Chrysalis consumption is still to be measured.
- The per-step figures use the step counts of the diagnostic build; the timings are from the final bench. Both use the same leftmost algorithm.

## 6. Reproduction

```powershell
cd "C:\code land\clean-rust\experiments\dragonfly-aho-v01\treatments"
cargo run --release --bin da03_work
cargo run --release --bin da03_bench -- 25000
```
