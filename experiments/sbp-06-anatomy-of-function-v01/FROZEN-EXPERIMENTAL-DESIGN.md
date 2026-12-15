# Frozen Experimental Design (`sbp-06-anatomy-of-function-v01`)

**Freeze Status:** Locked BEFORE running Stages A–C.

## 1. Independent Exact Reference Dual-Method Mandate
Every deterministic finite world (`A1`–`A5`) MUST be analyzed independently by BOTH:
1. **Partition Refinement (`Myhill-Nerode Right-Congruence Quotient`):** Iterative splitting over `(output_signature, transition_class_vector)` until fixpoint.
2. **Exhaustive Pairwise Distinguishing-Sequence BFS:** Minimum-length input witness search $w = (a_1, \dots, a_k)$ across all reachable state pairs $(s_1, s_2)$.
Acceptance requires `0` discrepancy in equivalence class count and partition structure, explicit distinguishing witnesses for every distinct pair, and exact transition-closure verification.

## 2. Seed Families (`DEV` vs `EVAL` Disjointness)
- **`DEV_CAL_FAM` (`[2601, 2602, 2603]`):** Used ONLY for Stage 0 sanity and internal feature-selection sanity calibration.
- **`EVAL_PRIMARY_FAM` (`[2701, 2802, 2903, 3004, 3105] x 24 = 120` paired episodes/cell):** Used for Stage A4 stochastic balance probes, Stage B Haar-orthogonal linear geometry ensembles, and Stage C fresh developmental world families.

## 3. Acceptance Gates
- **Exact Reference Gate:** `0` deterministic contract violations, dual-analyzer parity, valid witnesses for all distinct pairs, `0` transition closure breaches, `0` silent stale-current resurrections, `0` hidden-field accesses. Linear `float64` tolerance: `atol = 1e-10` (scaled cleanly by operator norm when `||M|| > 1`).
- **Functional Economy Gate:** Engineering advantage requires `>= 20%` reduction in **all-in measured persistent bytes** (including decoder, basis `U`, codebook, metadata, update table, and transition infrastructure) relative to strongest packed lossless baseline, at identical required capability behavior and `<=` all-in peak memory. Failure to pass cleanly is recorded honestly alongside the full Pareto frontier.
