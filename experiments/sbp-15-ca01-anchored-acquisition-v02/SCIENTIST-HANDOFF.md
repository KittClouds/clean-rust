# SCIENTIST HANDOFF (`24 Required Questions · FIREFLY XVII CA-1R`)

## I. Defect Reproduction & Exact Mathematical Regression (`R0–R1`)
- **Q1 (Defect Reproduced Independently):** Yes — in `v01/src/stage_p4_dim3.py` lines 103-105 (`Ls.append` before `Rs.append(inv(Ls[-1]))`), confirmed on R1.1 `swap(e1, e3)` rejecting true `M0` (`M0 e3 = e3 != e1`).
- **Q2 (Repaired Passed Every First-Link Case):** Yes — `197568/197568` (`0` failures).
- **Q3 (Defective Reference Expected Failures):** Yes — exact match: `28224` accidental passes (`P1 x = x`) and `169344` failures.
- **Q4 (Multi-Link Invariant Held):** Yes — `120/120` chains verified `M_i = L_i M_0^((-1)^i) R_i` across even/odd indices including `120` noncommuting chains, with future edges blocked.
- **Q5 (Defect Isolated to Transported-Audit Computation):** Yes — static AST/text scan across all 8 `v01` files proved `stage_p3_correction.py` used exact `Ls[i-1]/Rs[i-1]` and all acquisition/correction/donor-off functions never read `Ls/Rs`.

## II. Fresh `d=3` Acquisition & Exhaustive Audit Enumeration (`R2`)
- **Q6 (Fresh Reciprocal Chains Exact):** Yes — `120/120` reciprocal, `120/120` centralized, `120/120` correction, `120/120` wrong-anchor composite exact (`120/120` standalone wrong).
- **Q7 (Donor-Off & Retention Survived):** Yes — `120/120` donor-off exact (`0` donor calls/refits) with prior obligations intact across `K=4`.
- **Q8 (All Single-Audit Candidate Sets Agreed):** Yes — `3360/3360` rank 1 (`N=24`), `0` mismatches.
- **Q9 (All Pair Candidate Sets Agreed):** Yes — `45360/45360` (`5040` rank 1 / `40320` rank 2), `0` mismatches.
- **Q10 (All Triple Candidate Sets Agreed):** Yes — `393120/393120` (`3360` rank 1 / `174720` rank 2 / `215040` rank 3), `0` mismatches.
- **Q11 (Analytical Rank Distributions Exact):** Yes — per-chain exact `[28]`, `[42, 336]`, `[28, 1456, 1792]` (`54.71%` unique for triples).
- **Q12 (Cross-Stage Redundant Observations):** `5040` out of `35280` cross-stage pairs (`42/294 = 14.29%` = `1/7`); total cross+within pairs = `45,360`.
- **Q13 (Rank-3 Uniqueness):** Yes — every one of the `215040` rank-3 triples reduced compatible set size to `N = 1` uniquely identifying the anchor.

## III. Causal Controls, Historical Reconciliation & Verification (`R3–R4`)
- **Q14 (Matched Withholding Delivered Predecessor):** Yes — `360/360` forks delivered explicit `AcquiredBridge` JSON (`mean 256.25 B`, prior obligations intact).
- **Q15 (Withholding New Evidence Prevented Acquisition):** Yes — `360/360` kept all `168` `GL(3,2)` candidates compatible (`0` nonzero commits, forced bounds `1/168`, `1/7`).
- **Q16 (Contradictions Without Fault Blame):** Yes — `24/24` conflicting pairs produced empty `H(D)`, blocked commits cleanly, and recorded `culprit_blamed = False`.
- **Q17 (Missing Product Reconstruction):** Transport across an absent edge (`P2` removed) is blocked unless lawful composite evidence (`Mhat2 * Mhat1`) explicitly survives and is permitted.
- **Q18–Q19 (Historical Issues Resolved vs Unresolved):** Resolved `v01` `R8` binomial variance (`204` vs `216`), `R5` convention, `P4` internal vs aggregate B, `69,984` cross-stage denom, and `R7` gap via new `R3.1`; `v01` per-arm `ops/obs` omitted counters (`R1/R6/R8`) and non-P1 `P2.3` link permutations remain recorded as original `v01` limitations (not retroactively fabricated).
- **Q20 (Source & Raw Retrievability):** Yes — exact text companions in `companion_texts/` preserve `v01`, `v02`, `CA01R-REPAIR-DIFF.patch`, verifiers, and raw sample masks for direct `library_read_artifact` inspection.
- **Q21 (Physical Resource Safeguards Properly Measured):** Yes — every stage verified Win32 priority `0x4000`, `K32GetProcessMemoryInfo` OS peak working set `38.50 MiB <= 2048 MiB`, `min avail 13.006 GiB >= 2.0 GiB`, `21` samples.
- **Q22 (Original Transport Failure Preserved):** Yes — `v01` `RESULTS.json` (`dccdb0bf...`) & `stage_p4_dim3.py` (`6811bb99...`) verified byte-identical.
- **Q23 (Scoped Repair Readiness):** Within strict `Qualification: HOLD` / `ai_only` review, all 7 CA-1R gates (`R-A..R-G`) pass cleanly on scoped `d=3` transport repair & verification (awaiting Scientist 1 review; no automatic promotion).
- **Q24 (`CA-2` Assumptions to Remove):** Deterministic noiseless invertibility, synchronous oracle product admission, fixed exogenous basis scheduling, and unlimited local audit communication.
