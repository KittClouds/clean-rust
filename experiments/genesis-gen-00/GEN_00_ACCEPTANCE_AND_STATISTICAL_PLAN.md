# GEN-00 · Acceptance Criteria and Statistical Measurement Plan (DESIGN ONLY)

**Plan ID:** `GEN-00-ACCEPTANCE-STATS-V01`  
**Status:** `DESIGN_ONLY`  
**Target Design Disposition:** `GEN_00_BASELINE_ATLAS_DESIGNED_READY_FOR_OWNER_REVIEW`

---

## 1. Two-Stage Acceptance Criteria

### Stage A — Design-Review Acceptance Criteria (Current Milestone -> `GO` to Build & Populate `GEN-00`)
`GEN-00` design passes Owner & Dual-Scientist review iff:
1. All 7 deliverables exist under `experiments/genesis-gen-00/`, `GEN_00_ENVIRONMENT_MATRIX.json` parses cleanly with exact novelty/axis coverage across `G1..G6` and `G-A..G-F`, and the complete `15`-file `phoenix-lexical-qps` + `neon-standalone` lockfile digests trace to git HEAD `4daf48d04c9930255f2df05139f97343cc0c0f04`.
2. Canonical `phoenix-native/crates/phoenix-lexical-qps` shows `0` diffs (`git status`), `H1-QUAL-v04` remains untouched `ON_HOLD`, `fob01-p4/gen-0004-p4-c2` and Kammi Custody V02 show `0` contact.
3. Both **Invariance** and **Sensitivity** cells (including `BagCollision` vs `FullRepCollision` controls) are prospectively separated in `GEN_00_ENVIRONMENT_MATRIX.json`, and independent `BM25F_FULL` + `QPS_LEXICAL_POOL_ONLY` + `BM25_SINGLE_FIELD` decouple acquisition floors/pool caps from field-weighting and coherence scoring.

### Stage B — Future Execution-Closeout Acceptance Criteria (Once `GEN-00` Atlas Run Is Authorized)
A future `GEN-00` Baseline Atlas run is scientifically accepted (and eligible to freeze as the common `OPT-DEV` / `OPT-GEN` ancestor) iff **every** engineering and measurement check below passes (regardless of how high or low QPS scores — high failure counts are valid scientific baseline discoveries, NOT test failures):
1. **Determinism & Independent Reference Parity (`R5`):**
   - Double-run comparison on identical workload/seed yields **byte-identical `deterministic_result_sha256`** across rankings, scores, packing decisions, tokens/bytes used, and `A1..A4`/`P1..P5` attributions (`0` non-deterministic flips), with variable runtime telemetry cleanly excluded from deterministic hashes.
   - `QPS_V201_NAKED` passes `neon_lexical_substrate` unit & `redline_freeze` semantics (`0` drift). **Independent `BM25F_FULL`** is verified directly from raw `tokenize.rs` term frequencies & IDF math first (against reference unit fixtures), and separately cross-checked against `QpsIndex::lexical_score` (`<= 1e-5` on shared single-occurrence query groups).
2. **Isolation & Leakage Gate (`R3` & `R5`):**
   - Explicit allowlist manifest + protected-identity deny-list active; `0` 5-gram template/corpus overlaps across `ORDINARY_DEV`, `TRANSFER_DEV`, `GEN_00_DIAGNOSTIC`, and reserved `PROSPECTIVE_QUAL_FROZEN`; Tier 2 blinded annotator agreement logged (`Cohen's kappa` / span IoU + tie resolution).
3. **100% Funnel Conservation Check:**
   - At every depth and axis, stage counts satisfy exact accounting identity:
     `N_total == A1 + A2 + A3 + A4 + sum(P1..P5) + N_complete`
     with zero unassigned queries and zero hidden exclusions.
4. **Control Sanity Checks (Instrument Calibration & `R1`):**
   - On `G1_ZERO_OVERLAP_CONTROLS`: `>= 95%` of failed observable-gap items classify cleanly as `P1_LEXICAL_OBSERVABILITY_CEILING`.
   - On `G2_MATCHED_TOKEN_REVERSAL`: `BM25F_FULL` produces `BagCollision == true` (`|S_bm25f(W) - S_bm25f(F)| <= 1e-6`) on `100%` of token-bag-identical pairs, while `FullRepCollision` is evaluated independently using `(field, token, position, segment)` equality (`0` false impossibility claims on positional differences!).

---

## 2. Independent Endpoint Battery (Never Collapsed into One Score)

Per Charter Section 11, every `GEN-00` report logs three orthogonal measurement planes across `(arm x axis x novelty_tier)`:

1. **Discovery & Acquisition Plane:**
   - `ObsRate = N_obs / N_adm_ans`
   - `PoolRecall@256 = N_pool / N_obs` (plus conditional on `N_adm_ans`)
   - `MenuRecall@k` at `k ∈ {10, 24, 32}`
2. **Ranking & Calibration Plane:**
   - `nDCG@10`, `MRR@10`, `Recall@10` (independently computed — never inferred from `MRR` alone)
   - `StaleEvidenceAdmissionRate@budget` (`G6` superseded/out-of-window passage rate)
   - `SemanticFoilTopKRate@budget` (`G2/G5` distractor/foil admission rate)
   - `Observable_vs_Unobservable_Score_Gap` (AUC separating `outcome == Supported` from `G1_ZERO_OVERLAP` & `Insufficient`, verifying score calibration rather than crediting arbitrary zero scores)
3. **Fixed-Budget Evidence Delivery & Resource Plane:**
   - `WitnessSetComplete@budget` (both `/ N_fit` and `/ N_adm_ans`)
   - `OracleFit@budget` (`N_fit / N_adm_ans`)
   - Runtime latency `p50 / p95 / p99` (µs and `SearchStageNanos`: accumulation, selection, coherence, ordering)
   - `IndexBytes`, `PeakRSSBytes`, `allocations_grew == false` (warm path)

---

## 3. Statistical Measurement, Uncertainty & Multiplicity Plan

### 3.1 Unit of Resampling, Absolute vs. Gap Reporting, and Small Strata (`R6`)
- **Primary Inference Unit:** Independent **`family_id` cluster** (`N_fam = 49` across Tier 1; document/cluster unit on Tier 2).
- **Macro & Lower-Tail Estimation:**
  - **Family-Macro Mean:** $\bar{M}_{\text{fam}} = \frac{1}{|F|} \sum_{f \in F} \bar{M}_f$ (equal weight per family regardless of query count skew).
  - **Lower-Tail / Worst-Family Metrics:** Report BOTH `min_{f} M_f` (`WorstFamily`) AND `CVaR_0.20` (mean across bottom `20%` of families).
  - **Cluster Bootstrap CIs:** `10,000` stratified resamples over `family_id` within each `(axis, novelty_tier)` stratum to estimate **family-level uncertainty** (`95%` BCa / percentile CIs) on both absolute metrics and paired arm differences $\Delta(\text{QPS\_V201} - \text{BM25F\_FULL})$ and $\Delta(\text{BM25F\_FULL} - \text{BM25\_SINGLE})$.
- **Small Strata Rule (`|F| <= 3`):** Small diagnostic strata (such as `G1_ZERO_OVERLAP_CONTROLS` `3` families and `G2_CLAUSE_ORDER_INVARIANCE` `3` families) are reported **descriptively** (exact counts, proportions, and per-family range) rather than relying on underpowered asymptotic cluster CIs.

### 3.2 Independent Reporting of Absolute Performance, Uncertainty, and Generalization Gap (`R6`)
For any novel target tier $T \in \{\text{G-B}, \text{G-C}, \text{G-D}, \text{G-E}, \text{G-F}\}$ relative to familiar baseline `G-A` (`ORDINARY_DEV`):
$$\text{GenGap}(T) = M(\text{G-A}) - M(T)$$
Every summary table MUST report **`M(G-A)`**, **`M(T)` (absolute performance on novel tier)**, **family-level uncertainty (`95% CI` / `CVaR_0.20` / `WorstFamily`)**, and **`GenGap(T)`** in separate columns — never collapsing them. On future `OPT-GEN` vs `OPT-DEV` comparisons, a smaller `GenGap(T)` is disqualified if it arises from declining `M(G-A)` (violating parent-relative or ancestor-relative non-collapse floors).

### 3.3 Minimal-Pair Symmetry Tests (Invariance & Sensitivity)
For paired invariance/sensitivity suites (`pair_group_id`):
- **Invariance Loss (`Flip_Inv`):** Fraction of preserved minimal pairs where baseline passes original `x` and fails invariant transform `x'` (`McNemar exact two-sided test` on `(pass, fail)` vs `(fail, pass)` counts).
- **Sensitivity Contrast (`Delta_Sens`):** Fraction of collision minimal pairs `(x, y)` where engine correctly ranks `W_x` over `W_y` under query `q_x` **AND** flips to `W_y` over `W_x` under query `q_y` (`both-correct rate` vs `0.00` bag-tie baseline!).

### 3.4 Separation of Simultaneous CIs vs. Holm-Adjusted Hypothesis Testing (`R6`)
1. **Adjusted Hypothesis Testing:** Paired family-level $p$-values across the `6` axes (`G1..G6`, excluding descriptive `<= 3`-family sub-cells where noted) for the primary pairwise contrast (`QPS_V201 vs BM25F_FULL`) are controlled at family-wise $\alpha_{\text{FW}} = 0.05$ using **step-down Holm-Bonferroni** adjusted $p$-values.
2. **Simultaneous Confidence Intervals (Constructed Separately):** Because step-down Holm-Bonferroni adjusted rejections do not invert directly into uniform simultaneous confidence intervals, multi-axis simultaneous `95%` confidence bands are constructed **separately** via either exact **max-t studentized cluster-bootstrap simultaneous critical quantiles** (`FAS-S12 v02` method across axes) or Bonferroni-scaled per-axis `1 - 0.05/k` CIs, alongside unadjusted per-axis `95%` CIs for descriptive transparency.
3. **Tier 2 Unjudged Bounds (`G-F`):** Whenever `unjudged_in_top_k > 0`, report BOTH `Pessimistic` (unjudged = `0`) and `Optimistic` (unjudged = `max_grade`) `nDCG@10` / `Recall@10` bounds, explicitly logging `unjudged_rate` and `ambiguous_rate` per arm.

### 3.5 Provisional Sample-Size & Minimum Detectable Effect Note (`R6`)
All pre-execution power projections remain **PROVISIONAL** pending empirical estimation of intra-family correlation (`ICC`) and cross-family variance from the open `ORDINARY_DEV` pilot cohort. Under provisional design assumptions (`49` Tier 1 families, `8` queries/family, `16–17` families per partition tier), unmeasured variance/ICC prevents locking a fixed parametric MDE in advance; final confirmatory sizing for post-`GEN-00` qualification (`PROSPECTIVE_QUAL_FROZEN`) MUST be calibrated from measured `GEN-00` family-level standard deviations before prospective unsealing.
