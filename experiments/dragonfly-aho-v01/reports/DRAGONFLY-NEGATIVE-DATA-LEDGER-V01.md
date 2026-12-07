# DRAGONFLY-NEGATIVE-DATA-LEDGER-V01

**Phase:** DA-03 · **Directive:** DRAGONFLY-I-DA-01-V01 · **Campaign:** dragonfly-aho-v01
**Purpose:** Preserve every failed, superseded or rejected attempt in DA-03, with its measured result and cause (directive §57, §68). Superseded receipts are kept under `benchmarks/` with the `SUPERSEDED` label. Nothing was overwritten.

Times are local, 2026-12-06. Ratios are against Daachorse 0.4.1 unless stated. "Measured" means a timed or counted run. "Analysed" means arithmetic on measured geometry, not a run.

## Entries

### N-01 · Ring arbitration (treatment attempt 1), measured
- **What:** Leftmost arbitration with a ring of pending candidates, enumerating every terminal suffix at each byte.
- **Result (25k):** W5 leftmost R1 4.5182 s, R2 4.5206 s, against d04 0.0283 s (≈160×). W0 R2 0.3489 s (3.14×). W2 R2 0.4661 s (4.80×).
- **Cause:** Per-byte output enumeration. W5 overlapping produces 764,307,859 occurrences, so every byte enumerates dictionary chains.
- **Retained (25k):** R1 3,729,442 B (1.73×). This was the cheapest memory of any attempt.
- **Disposition:** Superseded by head-restart arbitration (N-02 onward).
- **Evidence:** `benchmarks/DA03-BENCH-25000-ATTEMPT-01-RING-SUPERSEDED.json`

### N-02 · Head-restart with a global finalization bound (attempt 2), measured
- **What:** Head-restart arbitration. A candidate was final once `t ≥ start + max_len`, where `max_len` is the longest pattern in the whole inventory. Each restart re-read up to `max_len` bytes after every match.
- **Result (25k):** W0 R2 0.8290 s (7.34×), W2 R2 0.8667 s (8.67×), W5 R2 0.2888 s (10.46×). W0 R1 1.5759 s (13.95×).
- **Cause:** The global bound is far looser than the state-local bound, so each match caused up to `max_len` bytes of re-reading.
- **Retained (25k):** R1 4,702,336 B (2.18×), R2 4,813,952 B (2.23×). The head arrays added 6 bytes per state, which pushed memory over T-MEM.
- **Disposition:** Superseded by N-03.
- **Evidence:** `benchmarks/DA03-BENCH-25000-ATTEMPT-02-HEAD-RESTART-SUPERSEDED.json`

### N-03 · Depth-bounded finalization with separate arrays (attempt 3), measured
- **What:** Finalize the best candidate once `t − depth(state_t) > best.start`. The state's depth bounds every open occurrence's start, so this test is exact, not a heuristic. Depth, head length and head identifier were held in separate arrays.
- **Result (25k):** W0 R2 0.2093 s (1.77×), W2 R2 0.2929 s (2.91×). W5 R2 0.1707 s (5.76×).
- **Retained (25k):** R1 4,702,288 B (2.18×). The T-MEM miss from N-02 persisted.
- **Disposition:** Kept as the arbitration rule. The layout was superseded by N-04.
- **Evidence:** `benchmarks/DA03-BENCH-25000-ATTEMPT-03-DEPTH-BOUNDED-SUPERSEDED.json`

### N-04 · Per-state record of 16 bytes (attempt 4), measured
- **What:** The head, the failure target and the edge start were combined into one 16-byte record per state, to test whether separate-array cache misses caused the W2 gap.
- **Result (25k):** W0 R2 0.2058 s (1.74×), W2 R2 0.2850 s (2.67×). W2 improved only 3% over N-03, so separate-array misses are not the main cause of the W2 gap.
- **Retained (25k):** R1 4,702,252 B (2.18×), R2 4,813,868 B (2.23×). **T-MEM fails.**
- **Disposition:** Superseded by N-05. The record layout is kept; the terminal array is removed.
- **Evidence:** `benchmarks/DA03-BENCH-25000-ATTEMPT-04-STATE-RECORD-SUPERSEDED.json`

### N-05 · Terminal array removed (correction, adopted), measured
- **What:** A state is terminal exactly when its head length equals its depth. The separate terminal array was dropped and terminality is derived (`own_id`). Overlapping output is unchanged, and the leftmost path does not read the array.
- **Result:** Retained R1 4,053,664 B (1.88×), R2 4,165,280 B (1.93×) at 25k. At 200k, R2 is 1.88×. **T-MEM passes.** Parity: 0 mismatches.
- **Accounting check:** The change is exact. Removing the terminal array saves 162,141 × 4 = 648,564 bytes of capacity, and the `Packed` struct loses one 24-byte `Vec` header. 4,702,252 − 648,564 − 24 = 4,053,664, the reported R1 figure.
- **Disposition:** Adopted. This is the final layout.
- **Evidence:** `benchmarks/DA03-BENCH-25000-V01.json`, `benchmarks/DA03-BENCH-200000-V01.json`, `receipts/DRAGONFLY-DA03-TREATMENT-PARITY-V01.json`

### N-06 · Daachorse 0.4.1 refuses an empty inventory, measured
- **What:** Daachorse 0.4.1 returns `InvalidArgument` for an empty pattern set (`patvals.len() >= 1`).
- **Result:** Two behavioural fixtures have an empty expected result. For them the reference cannot run.
- **Handling:** Counted as `reference_not_applicable_empty_inventory`. The oracle and the treatments agree on the empty result. This is not a treatment failure. An earlier count of four mismatches was this same refusal before the rule was added.
- **Evidence:** `receipts/DRAGONFLY-DA03-TREATMENT-PARITY-V01.json` (`fixtures.reference_not_applicable_empty_inventory = 2`)

### N-07 · Deeper dense prefix (depth ≤ 3), analysed, not admitted
- **What:** Extend the dense rows from depth ≤ 2 to depth ≤ 3, to reduce W2's sparse-path steps.
- **Arithmetic:** Depth ≤ 3 holds 1,888 states (1 + 18 + 90 + 1,779). The extra 1,779 rows cost 1,821,696 B. R2 retained would be 5,986,976 B, which is 2.77× Daachorse.
- **Disposition:** Not admitted. It violates T-MEM (≤ 2.0×). It was not run.
- **Evidence:** Geometry from `receipts/DRAGONFLY-STATE-GEOMETRY-ATLAS-V01.json`. Coverage from `DRAGONFLY-SCAN-FRONTIER-V01.md` §3(c).

### N-08 · Dropping the dictionary links, analysed, not built
- **What:** Remove the dictionary link (4 bytes per state) and derive overlapping output by walking the full failure chain.
- **Analysis:** Overlapping would walk every failure node per byte. Repetitive inventories have depth up to 251 (W5 at 25k), so per-byte cost could reach the state depth. This would move overlapping to a per-byte walk of unbounded length.
- **Disposition:** Rejected on analysis. Not built and not measured.

### N-09 · Restart re-read share (diagnostic), measured
- **What:** Counted automaton steps for a leftmost scan at 25k.
- **Result:** Extra steps (re-read) are 50% of W0's steps, 33% of W4's, 26% of W2's, and at most 2% on W1, W3 and W5.
- **Implication:** Removing re-reads alone would bring W2 to about 2.10× (estimate: 2.64 ÷ 1.257). It would not clear T-SCAN on its own.
- **Disposition:** Recorded. Not a candidate change.
- **Evidence:** `treatments/src/bin/da03_work.rs` (diagnostic output in `DRAGONFLY-SCAN-FRONTIER-V01.md` §3)

### N-10 · W2 leftmost scan misses T-SCAN, measured
- **Result:** 2.64× Daachorse 0.4.1 at 25k (gated); 2.34× at 200k (reported).
- **Disposition:** SCOPED under envelope §3. Carried as residual R-01 in `DRAGONFLY-TREATMENT-SELECTION-V01.md`.

### N-11 · Overlapping mode slower than Daachorse Standard, measured
- **Result:** 1.8–2.3× on W0, W2, W4 and W5 at 25k. W5 overlapping delivers 764,307,859 occurrences.
- **Cause:** Output volume. Overlapping is not gated.
- **Disposition:** Recorded (residual R-02).

### N-12 · The DA-02 kernel (R0) is not production-ready for leftmost scans, measured
- **Result:** R0 retained 15,105,872 B at 25k (6.99×, fails T-MEM). W5 leftmost 4.41 s at 25k (142×).
- **Disposition:** Not the candidate. Superseded: the production crate adopted R2 (residual R-03, closed; see `DRAGONFLY-PRODUCTION-PORT-V01.md`). The R0 receipts remain in git history and the R0 fault counts are kept in that report.

### N-13 · Daachorse 5.1.0 is faster than R2 on several leftmost workloads, measured
- **Result:** At 200k, d50 leftmost is faster than R2 on W0 (0.1783 s against 0.4285 s), W1, W2 and W4. At 25k, d50 is faster on W1 and W5.
- **Disposition:** Recorded as a valid reference result (directive §35). Not a defect to hide.

## Summary

Four layout and arbitration attempts failed one or more gates before the final layout passed T-COR, T-BUILD, T-MEM and T-ALLOC. The final layout still misses T-SCAN on W2 (N-10). The residual is carried to `DRAGONFLY-TREATMENT-SELECTION-V01.md` §6.
