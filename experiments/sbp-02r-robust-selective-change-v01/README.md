# FIREFLY IV · SBP-02R · The Ridge of Selective Stability

- **Program:** FIREFLY (`Camp II: The Ridge of Selective Stability`)
- **Campaign:** `sbp-02r-robust-selective-change-v01`
- **Science Lead:** Scientist 1
- **Operator:** Hildi
- **Disposition:** `INDEPENDENT_EXPLORATORY_RESEARCH`
- **Qualification:** `HOLD` (not authorized by this campaign)
- **Execution:** Isolated CPU-only (`CUDA_VISIBLE_DEVICES="-1"`, `<= 2` threads, Windows `BELOW_NORMAL_PRIORITY_CLASS` `0x4000`)

## Parent Lineage (Read-Only, Unmodified)
- `SBP-00`: `C:\code land\clean-rust\experiments\sbp-00-selective-bounded-propagation-v01` (`research:run:sbp-00:firefly:20261201T2052Z`)
- `SBP-01`: `C:\code land\clean-rust\experiments\sbp-01-imperfect-coordinates-v01` (`research:run:sbp-01:firefly2:20261201T2158Z`)
- `SBP-02`: `C:\code land\clean-rust\experiments\sbp-02-atlas-selective-change-v01` (`research:run:sbp-02:firefly3:20261201T2302Z`)

## Staged Gate Architecture
1. **Stage A — Closure & Instrument Audit** (`src/stage_a_closure.py`): Closes exposed SBP-02 seams (`G08 D4 0.4755`, `1024 B 0.3500 vs 6/20`, missing `8192 B` row, `CE-09 0.9899 vs 0.7071`, source receipts & parent hashes) and emits `STAGE-A-DISPOSITION.json` BEFORE affected Stage B/C conclusions.
2. **Stage B — Robust Geometric Selectivity** (`src/stage_b_robust.py`): Sherman-Morrison normalized-ridge identity, relaxed necessary norm bound, exact convex Euclidean-ball feasibility/minimization solver, uncertainty calibration & misspecification, overlapping uncertainty sets, and fresh paired `R00..R10` evaluations (`5` seeds x `24` episodes).
3. **Stage C — Temporal Integrity & Iter2 Causal Ablations** (`src/stage_c_temporal.py`): Trajectory drift covariance decomposition (`T in {1,10,50,100,500}`), explicit no-op vs small legitimate revision, history-aware anchoring, and full `Iter2_HybridResCache_Deadband` causal ablations + all 12 Stage B/C counterexamples (`CE2R-01..CE2R-12`).
4. **Deliverables & Registration** (`src/build_sbp02r_deliverables.py`): Compiles `RESULTS.json`, `MECHANISM-REGISTRY.json`, `PARETO-CANDIDATES.json`, `REPRODUCTION-RECEIPTS.json`, and completes all closeout reports and `SCIENTIST-HANDOFF.md` under `proposed` authority.
