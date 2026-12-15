# Historical Reconciliation — CA-2 v01 (`sbp-15-ca02-acquired-geometry-v01`) vs CA-2R (`v02`)

- **Preserved Parent Run:** `research:run:sbp-15-ca02-acquired-geometry-v01:firefly17-ca02-20261203t1416z:a001` (`Qualification: HOLD`, `ai_only`, immutable exploratory baseline).

1. **Adjacent-vs-Cumulative Topology Deviation:** v01 accidentally generated `C[i] = M[i] @ C[i-1]` (`CUMULATIVE_PRODUCT`); CA-2R restores `P[i] = M[i] @ M[i-1]` (`ADJACENT_FACTOR`) and tests both topologies in paired comparison (`R2`).
2. **Oracle Interpretation:** v01 `R8` fed `C[i-1]` (`cond ~ kappa^3`), causing oracle saturation at `k=100`; CA-2R separates `M[i-1]` adjacent oracle from `C[i-1]` cumulative oracle.
3. **Donor Competence Metric:** v01 `E1` normalized `P_prev` by `sqrt(d)` instead of `M[i-1]`; CA-2R evaluates standalone `H[i-1]` vs `M[i-1]` across `2,880` noisy adjacent links (`R3`).
4. **Complete-Prefix Clones vs Fresh Workers:** v01 `E3` initialized blank workers on forks; CA-2R deep-serializes complete A/B state via `export_full_state_bytes()` / `clone_from_state_bytes()` across `720` groups (`2,880` branches).
5. **Array Loop vs Real Operational Execution:** v01 Stage F used raw array math with post-hoc byte lengths; CA-2R Stage R4 executes ALL `720` trajectories/policy through persistent OS IPC child workers.
6. **Communication Accounting:** Separated external support bytes, audit request/response bytes, and interlearner bridge bytes without sender/receiver double-counting.
7. **Uncertainty Amendments:** Fixed Stage C `U1` indexing & non-survival mask cleanly pre-freeze in CA-2R (`u1_failed` tracked honestly).
8. **EVAL Exposure History:** v01 re-froze after runtime bugs without an exposure ledger; CA-2R enforces monotone `EXPOSURE-LEDGER.jsonl` and clean pre-EVAL freeze.
9. **Hypothesis Assignment:** Restored all eight original `CA2-H1..CA2-H8` scientific meanings.
10. **Allocation Lifetimes:** Replaced v01's `0`-entry ledger with populated `ALLOCATION-LIFETIME-LEDGER.jsonl`.
11. **Partial Functionality:** Replaced rejection-only TSVD with executable `PartialCommit` supporting in-subspace probes and outside-subspace denial.
12. **Matched-Evidence Pooled Comparators:** `F6` matches `F2` and `F5` realized admitted subsets separately without leaking blocked future tapes.
