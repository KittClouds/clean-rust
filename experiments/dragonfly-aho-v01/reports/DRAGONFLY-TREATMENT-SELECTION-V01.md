# DRAGONFLY-TREATMENT-SELECTION-V01

**Phase:** DA-03 · **Directive:** DRAGONFLY-I-DA-01-V01 · **Campaign:** dragonfly-aho-v01
**Decision:** R2 (packed CSR, dense rows for depth ≤ 2, head-restart leftmost-longest arbitration) is the selected treatment.
**Evidence:** `DRAGONFLY-REPRESENTATION-ECONOMICS-V01.md`, `DRAGONFLY-SCAN-FRONTIER-V01.md`, `DRAGONFLY-NEGATIVE-DATA-LEDGER-V01.md`.

## 1. Decision

Select **R2**:

- The packed CSR layout of R1, with one 20-byte record per state (depth, head, failure target, edge start, dictionary link) and flat, sorted edges.
- Fully resolved 256-entry rows for the breadth-first prefix of states at depth ≤ 2 (109 rows at both measured scales; the cap of 16,384 does not bind).
- Leftmost-longest arbitration by head-restart with depth-bounded finalization (`leftmost_longest`, `packed.rs`).
- Overlapping delivery through dictionary chains in contract order (`overlapping`).

R2 is ported into the production kernel (`rust/dragonfly/crates/dragonfly-aho`). Parity, fault sensitivity and production economics are recorded in `DRAGONFLY-PRODUCTION-PORT-V01.md` (see residual R-03, closed).

## 2. Candidates

| Candidate | Status | Basis |
|---|---|---|
| **R0** transparent sparse reference | Not selected. Kept as the DA-02 baseline and verification reference | Retained 6.99× Daachorse 0.4.1 at 25k (fails T-MEM). Leftmost 3.3×–142× Daachorse |
| **R1** packed CSR, no dense rows | Not selected. The fallback layout (R2 without the dense rows) | Passes T-MEM (1.88×). Slower than R2 on every leftmost workload (see §3) |
| **R2** packed CSR plus dense depth ≤ 2 | **Selected** | Passes T-MEM (1.93×, 1.88×) and T-BUILD. Fastest packed treatment. W0 passes T-SCAN; W2 fails it (recorded, SCOPED) |
| **R3** independent double-array | **Not admitted in DA-03** | The W2 gap is evidence of opportunity (`SCAN-FRONTIER` §3), but the directive's admission test also asks for remaining budget and proportionate complexity. Neither is shown. Not required under the envelope. Carried as residual R-01 |
| **AHO-05** selective prefilter | **Not admitted in DA-03** | No prefilter was built or measured in DA-03. The scan gap is per-step cost, not avoidable work, so no prefilter evidence was gathered |
| Daachorse 0.4.1 | Primary reference | — |
| Daachorse 5.1.0 | Additional reference | Faster than R2 on several leftmost workloads (§3). Reported |

## 3. Multi-objective comparison (directive §53, in the stated order)

The directive lists eight criteria. Each is scored against the evidence for the three packed candidates.

| # | Criterion | R0 | R1 | R2 (selected) |
|---|---|---|---|---|
| 1 | Mandatory correctness | Passes parity | Passes parity | Passes parity |
| 2 | Resource limits (retained ≤ 2.0× d04) | 6.99× **fail** | 1.88× pass | 1.93× pass (1.88× at 200k) |
| 3 | Required responsiveness (T-SCAN, leftmost, 25k) | W0 3.28×, W2 4.84× | W0 2.65×, W2 3.21× | W0 **1.64× pass**, W2 2.64× **fail** |
| 4 | Freshness | Not applicable to DA-03 (DA-04/05) | — | — |
| 5 | Lifecycle economy | Build 0.040 s at 25k, 0.706 s at 200k | Build 0.038 s at 25k, 0.737 s at 200k | Build 0.040 s at 25k, 0.749 s at 200k (T-BUILD pass) |
| 6 | Scan economy (all six workloads, both scales) | Slowest | Slower than R2 on every workload | **Fastest packed treatment on every workload** |
| 7 | Representation cost | 15.1 MB (25k) | 4.05 MB (25k) | +111,616 B over R1 (+2.75% at 25k, +0.35% at 200k) |
| 8 | Implementation simplicity | Simplest code, slowest | One layout, no dense rows | One dense-fill loop and a dense read in `step`; otherwise the R1 layout |

**Why R2 over R1.** Criterion 8 favours R1 by one dense-fill loop and one table read. Criteria 2 and 6 separate them the other way. R2 is at least as fast as R1 on every leftmost workload at both scales. At 25,000 patterns the speed-ups are W0 1.61×, W1 6.2×, W2 1.22×, W3 2.7×, W4 1.42×, W5 1.01×. The cost is 111,616 bytes and no measured construction penalty. §53 says to prefer the simplest treatment with meaningful demonstrated economic advantages. R2's advantage is large and the extra code is small, so R2 is selected.

**Why not R0.** R0 fails T-MEM (6.99×). Its leftmost time on W5 is 142× Daachorse at 25k. R0 arbitrates with a ring of pending candidates, which is the mechanism that N-01 records as the W5 pathology: per-byte output work. R0 is kept as the verification baseline, not as the production engine.

**Why not R3 yet.** See §5 residual R-01.

## 4. Freeze note

The envelope froze the acceptance targets before measurement (§3 of `DRAGONFLY-OPERATING-ENVELOPE-V01.md`). The candidate set was not frozen before the first measurement. It was reached through four layout and arbitration corrections (N-01 to N-04), each measured under the same protocol. The final chain (1,000, 25,000 and 200,000 patterns) ran on the final source. That source did not change after the final parity run. The selection rests on that final chain and on the attempt history recorded in the ledger. The ledger is the place to check the history; it is not hidden.

## 5. DA-03 gate status (treatment level)

| Gate | Requirement (envelope §3) | Result | Evidence |
|---|---|---|---|
| T-COR | 0 mismatches vs oracle and Daachorse 0.4.1 on all fixtures and ≥ 10,000 seeds | **PASS** | `receipts/DRAGONFLY-DA03-TREATMENT-PARITY-V01.json`, `pass: true`: 476 fixture checks, 120,000 seeded checks (seeds 1–10,000), 168 large-inventory checks; 0 mismatches. Bench digests agree across all engines at 1k, 25k and 200k |
| T-BUILD | ≤ 2.0 s, 200,000 patterns, median of 5 | **PASS** | R2 median 0.7488 s |
| T-MEM | ≤ 2.0× Daachorse 0.4.1 retained | **PASS** | R2 1.928× at 25k; 1.882× at 200k |
| T-SCAN | W0 and W2 at 25k, ≤ 2.0× Daachorse 0.4.1 time, median of 7 | **PARTIAL.** W0 1.64× pass; W2 2.64× **fail** | Recorded as SCOPED under envelope §3 |
| T-ALLOC | 0 allocations per steady-state W0 scan | **PASS** | Counting allocator: 0 allocation calls per steady-state leftmost scan, every engine |
| T-ORD | Stream order, identifiers, spans | Not applicable to DA-03 | DA-04 |
| T-REF | One refusal test per limit in §2 of the envelope | Not executed for the production crate | Production limit tests belong with the DA-02/DA-06 crate |
| T-CONC | 8 readers + 1 publisher, 60 s | Not applicable to DA-03 | DA-05/DA-06 |
| T-REUSE | No recompilation for no-change batches; digest ≤ 5% of build | Not applicable to DA-03 | DA-05 |
| T-LIFE | Publication ≤ 2.0 s at 200,000 | Not applicable to DA-03 | DA-04/DA-05 |
| T-CONSUMER | Standalone and Chrysalis examples match transcript | Not applicable to DA-03 | DA-04/DA-06 |

## 6. Residuals carried forward

- **R-01: W2 leftmost scan 2.64× Daachorse 0.4.1 at 25k (T-SCAN miss).** The sparse path is the cause (`SCAN-FRONTIER` §3). The options are: accept the SCOPED result, or test R3 (independent double-array) under directive §29. R3's admission test is not met in DA-03. The DA-06 disposition decides which applies.
- **R-02: Overlapping mode 1.8–2.3× Daachorse `Standard` on W0, W2, W4 and W5 at 25k.** Not gated. Output-volume bound.
- **R-03: Production port. Closed.** The kernel crate (`rust/dragonfly/crates/dragonfly-aho`) now runs R2 with the kernel's budget and cancellation semantics. Kernel parity (10,040 automata, 0 mismatches), fault modes 1 to 7 (all detected) and the crate tests pass. Production economics: retained 1.928× (25,000) and 1.882× (200,000) Daachorse 0.4.1; build 0.618 s at 200,000; zero allocations per steady leftmost scan; W0 1.70× and W2 2.75× at 25,000 (see `DRAGONFLY-PRODUCTION-PORT-V01.md`).
- **R-04: No prefilter evaluated (AHO-05).** Not admitted in DA-03.
- **R-05: Consumer lexicon not measured.** All inventories are labelled synthetic. DA-04 measures the Alex and Chrysalis surfaces.

## 7. Deliverable index

- `reports/DRAGONFLY-REPRESENTATION-ECONOMICS-V01.md`
- `reports/DRAGONFLY-SCAN-FRONTIER-V01.md`
- `reports/DRAGONFLY-TREATMENT-SELECTION-V01.md` (this document)
- `reports/DRAGONFLY-NEGATIVE-DATA-LEDGER-V01.md`
- `receipts/DRAGONFLY-STATE-GEOMETRY-ATLAS-V01.json`
- `receipts/DRAGONFLY-DA03-TREATMENT-PARITY-V01.json`
- `benchmarks/DA03-BENCH-{1000,25000,200000}-V01.json` (final chain)
