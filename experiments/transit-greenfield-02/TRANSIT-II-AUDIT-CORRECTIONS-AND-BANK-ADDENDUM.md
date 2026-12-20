# TRANSIT · GREENFIELD I–II · APPEND-ONLY AUDIT CORRECTIONS & SURVIVING ORGAN BANK

- **Document Role:** Append-only closeout addendum, audit amendment ledger, and surviving organ bank (`RESEARCH / DEV-ONLY`)
- **Terminal Disposition:** `CONCUR_TRANSIT_GREENFIELD_II_COMPLETE_SCOPED__BANK_SURVIVING_ORGANS__APPEND_AUDIT_CORRECTIONS__CLOSE_ACTIVE_EXPLORATION`
- **Immutable Baseline Predecessors:**
  - `experiments/transit-greenfield-01` @ `8736b1f2` (unmodified)
  - `experiments/transit-greenfield-02` @ `f5a7f534` (unmodified; this document and its sibling JSON receipt are purely additive)
  - `H1` assets and canonical production crates remain untouched (`0` code edits; `0` promotion)
- **Peer Review Anchors:**
  - Scientist 2 Six-Amendment Audit: `note_ab7aaf07a3694173`
  - Scientist 1 Terminal Review & Affine-Isometry Refinement: `note_0b1190f423694cfa`
  - GF-II Checkpoint Record: `note_1123d83de39c4d39` / `research:transit-greenfield-02-run-20261210`

---

## 1. Non-Modification & Closeout Governance

1. All original Transit Greenfield I & II published reports (`TRANSIT-II-REPORT.md`, `TRANSIT-II-DISPOSITION.md`, `TRANSIT-II-MISSING-EDGE-ACQUISITION.md`, `TRANSIT-II-CONDITIONAL-GLS-ATLAS.md`, `TRANSIT-II-NATIVE-ECONOMICS.md`, `TRANSIT-II-COMPUTATIONAL-ORGAN-INVENTORY.md`), code, tests, raw artifacts, and existing Kammi V3 records are **preserved unaltered** as historical evidence of the run as executed at commit `f5a7f534`.
2. This file is an **append-only** amendment capturing both scientists' verified corrections, the direct code check on the `M5` timing boundary in `crates/transit-ii-harness/src/main.rs`, the affine-isometry contraction refinement, the banked surviving organ inventory, and formal closure of active Transit exploratory research.

---

## 2. Append-Only Audit Corrections Ledger

### Correction A1 · `kammi_produced_jina` Attribution, Cross-Benchmark Policy Dependence & Metric Units
- **Error in baseline summaries:** `TRANSIT-II-REPORT.md`, `TRANSIT-II-MISSING-EDGE-ACQUISITION.md`, and `note_1123d83de39c4d39` attributed Jina `kammi_produced` `R@10 = 0.704545` (`MRR = 0.327607`) to orthogonal residual transport `M3_orth_res_k1`.
- **Verified raw receipt (`artifacts/stage4_missing_edge_results.json`, `n_te = 44`, `symbolic_masked = 0.0`):**
  - `kammi_produced_jina`: `M1_mean_offset` achieved `R@10 = 0.704545` (`MRR = 0.327607`, `R@1 = 0.159091`), whereas `M3_orth_res_k1` scored `R@10 = 0.590909` (`MRR = 0.304931`, `R@1 = 0.159091`) and `ordinary_cosine` scored `R@10 = 0.545455` (`MRR = 0.232754`).
  - `kammi_produced_gemma`: `M1_mean_offset` and `M3_orth_res_k1` tied at `R@10 = 0.613636` (`ordinary_cosine = 0.363636`), with `M3_orth_res_k1` ahead on `R@1` (`0.136364` vs `0.113636`) and `MRR` (`0.301863` vs `0.273806`).
- **Scope & Policy Nuance Across Real-Edge Tasks (Same Raw Receipt):**
  - The comparison `.136364 / .272727` (`M5_factored_k2`) vs `.363636 / .545454` (`ordinary_cosine`) is **`R@10` recall**, not cosine similarity.
  - On `ast_sibling` (`full_pool_5040`), `M1_mean_offset` slightly exceeded `M3_orth_res_k1` on `R@10` (`0.42857` vs `0.42726` Gemma; `0.39712` vs `0.39187` Jina), whereas `M3_orth_res_k1` slightly led on `MRR` (`0.21324` vs `0.21141` Gemma; `0.17990` vs `0.17932` Jina).
  - On `ast_child_to_parent`, `M3_orth_res_k1` led `M1_mean_offset` on `full_pool_5040` `R@10` (`0.17738` vs `0.12916` Gemma; `0.17336` vs `0.14811` Jina), `M5_factored_k2` led `R@1` on `full_pool_5040` (`0.03559` Gemma, `0.03330` Jina), and `M2_affine` led `doc_scoped_masked` (`R@10 = 0.76866` Gemma, `0.81515` Jina) despite collapsing on full-pool `kammi_produced` (`0.04545`) and `kammi_derived_from` (`0.000`).

### Correction A2 · `M5` Native End-to-End Timing Boundary (`crates/transit-ii-harness/src/main.rs:167-196`)
- **Direct source verification of `crates/transit-ii-harness/src/main.rs`:**
  - Line `168`: `let a_f64: Vec<f64> = compiled.apply(&q_f64);` executes **before** timer `t1 = Instant::now();` (line `176`).
  - Therefore `m5_single_vector_fuse_us` (`3.7 us` warm p50) timed only `FactoredQueryCompiler::fuse(&q_f64, &a_f64, 2.0)` + `f32` conversion, and reported `m5_e2e_single_tq4_us` (`263.0 us` warm p50 = `fuse + tq4_search_5040_us 258.7 us`) **excluded affine head preparation (`compiled.apply`)**.
  - By contrast, `M4` (`m4_path_and_twoband_prep_us = 31.3 us` p50; `m4_e2e_single_tq4_us = 292.1 us` p50) executed both `compiled.apply(&q_f64)` and `band.apply_exit(&z, 3.0)` inside `t0` (line `170-174`).
  - Additionally, line `196` in `m5_shortlist20_plus_rerank_us` (`275.3 us` warm p50) passed `&q_m4_32` to `exact_rerank_candidates_into` after anchor `tq_idx.search_into(&q_anc32, 20, ...)` rather than `&q_m5_32` (both are normalized 768D `f32` vectors so rerank arithmetic cost is equivalent, recorded here for audit accuracy; shortlist search also excluded head prep).
  - Unmeasured full warm E2E `M5` (including path/spectral head preparation) was not separately benchmarked in `stage5_native_economics.json` (`shared_path_2hop_compile_us` cold compile was `153.9 us`); non-additive p50 estimates place warm E2E `M5` in the ~`280-294 us` neighborhood if head prep is ~`16.5-31.3 us`.

### Correction A3 · `M5` & `Shortlist20` Scope, Non-Independent Splits, and Benchmark Decoupling
- **Exact 3-fold `matched_joint=False` means (`artifacts/stage2_six_arm_results.json`):**
  - `M5_factored_single_vec`: `1.0000` (2-hop Gemma & Jina), `0.9583` (3-hop Gemma), `0.6458` (3-hop Jina; Jina 3-hop `wrong_entity` rates `[0.0, 0.0625, 0.125]`, mean `0.0625` — not zero everywhere).
  - `M5_shortlist20_rerank`: failed on Gemma (`0.4375` 2-hop, `0.0000` 3-hop) and collapsed on Jina 3-hop (`0.5417`), **but achieved `1.0000` on Jina 2-hop** (`1.0000 / 1.0000 / 1.0000` across `frozen_stratified`, `rot1`, `rot2`). Two-stage shortlist collapse is producer- and hop-dependent, not universal.
- **Sample-size & benchmark separation:**
  - `gf2_observatory_corpus.json` contains `672` synthetic structured items (`48` entities x `2` templates x `7` roles); `3` entity-disjoint folds yield `n_queries = 16` per `E3` test fold (`1` query = `6.25 pp`, rotated slices are not independent datasets).
  - `mode_orthogonal_shared M3=M4=M5=1.000` (`stage2_six_arm_results.json`) was measured on the `16`-query Gemma `frozen_stratified` 2-hop ablation slice, not across all folds/hops.
  - Exact single-vector vs factored ranking equivalence (`< 1e-12`) was verified in `transit-ii-kernels` over exact `f64`/`f32` vectors, whereas `.b4.phxq1` latency (`258.7 us` warm p50) was measured on the `5,040`-vector `h0_scale` index (not an end-to-end TQ4 task accuracy run on `672` vectors).
  - Constructed `1.000` scores must **not** be extrapolated to natural prose where GF-I measured `eval_natural = 0.000`.

### Correction A4 · Conditional GLS Realized Loss, Duplicate Rate Boundaries, Coverage & Typo Fix
- **Realized loss vs MSE win boundary (`artifacts/stage3_conditional_gls_results.json`):**
  - On `gf2_observatory_7probe_d8_shrink0.08` (`shrink_full 0.08`), `G5_cond_GLS_MSE` cut `mean_emp_mse_L` to `0.045202` (`-36.8%` vs `G0 0.071576`, `-29.7%` vs `G1 0.064271`, `-19.5%` vs `G2/G3 0.056129`; exhaustive `G7 = 0.043914`). However, even there `G5` trailed `G0` on downstream `mean_hit1_z` (`0.571` vs `0.618`) and showed severe empirical undercoverage (`mean_cov95 = 0.441`).
  - Under `gf2_observatory_7probe_d8_s0.2` (`0.059711` vs `0.056061`), `gf2_observatory_7probe_d4_s0.2` (`0.060647` vs `0.056226`), and `gf2_observatory_7probe_d4_shrink_full_s0.5` (`0.060223` vs `0.056346`), independent selectors (`G2/G3`) outperformed `G5` (and `G7`: `0.059555`, `0.060099`, `0.059821`) on realized `mean_emp_mse_L`; across all `factorial` runs, `G5` never outperformed `G1_best_single`.
- **Precision corrections to baseline narrative:**
  1. **Duplicate rejection (`dup_co_selected_rate = 0.00`) requires dependence-aware covariance (`cov_mode != diag`):** Under `factorial_7probe_d8_diag_s0.0`, `G4` and `G5` both yielded `dup = 1.00` (and `G7 = 0.80`), matching `G2/G3` (`1.00`).
  2. **Naive independent duplicate rate range:** Across `factorial` tested runs with duplicates (`cov_mode != diag` or `clean`), `G2/G3` duplicate co-selection spanned **`0.20..1.00`** (specifically `G3 dup = 0.20` on `shrink_to_block s=0.15/0.35` and `low_rank_diag`), not uniformly `0.40..1.00`.
  3. **Empirical `Cov95` scope:** `Cov95 <= 0.65` applies to the **multi-probe** GLS/independent runs (`G2..G7`, max `0.653` on `G7` in `gf2_observatory_7probe_d4_s0.2`), whereas single-probe `G0/G1` reached `0.781`/`0.783`/`0.741` in lower-dimensional or diagonal runs.
  4. **Scenario typo fix (`TRANSIT-II-CONDITIONAL-GLS-ATLAS.md`):** `Cov95 = 0.641..0.647` (`G5`/`G4`) vs `0.318` (`G2/G3`) belongs to **`gf2_observatory_7probe_d4_s0.2`** (`shrink_to_block 0.2`), whereas `gf2_observatory_7probe_d4_shrink_full_s0.5` scored `0.571` (`G4/G5/G7`) vs `0.353` (`G2/G3`).
- Empirical undercoverage reflects non-independent shared entity/probe structure and covariance misspecification in addition to finite sample-to-dimension (`n ~ p`). `ConditionalGlsSelector` remains a dependence-aware mathematical selection organ, not a calibrated uncertainty guarantee.

### Correction A5 · Contractive Ridge vs Orthogonal Procrustes Mechanism & Unimplemented `kappa` Gating
- **Spectral shrinkage equality:** In `operator_variant_ablation`, `mode_contractive_shared` and `mode_unconstrained_shared` both recorded `hop_op_norms = [1.0, 1.0]` and identical scores (`M3 = 0.4375`, `M4 = 0.75`, `M5 = 1.0`) because ridge regression already yielded singular values `<= 1` (`max(..., 1.0)` over `x_perp`), shrinking the in-subspace signal relative to unit `x_perp`. By contrast, `mode_orthogonal_shared` (`K in O(r)`) preserved in-subspace norm (`||M||_op = 1.000`, reaching `M3 = M4 = M5 = 1.0` on that slice).
- **Routing status:** Any adaptive SNR-gated `kappa` rule combining symbiotic retrieval and `M5` remains a **proposed hypothesis** only; no adaptive `kappa` gate is implemented or benchmarked in `transit-ii-kernels` or `transit-ii-harness`.

### Correction A6 · Affine-Isometry Mathematical Refinement (`note_0b1190f423694cfa`)
- For any shared orthonormal basis `V` (`V^T V = I_r`) and orthogonal `Q` (`Q^T Q = I_r`), the operator `M = (I - V V^T) + V Q V^T` satisfies `M^T M = I` exactly: it acts as an exact **ambient affine isometry** (before final unit normalization) that fixes the orthogonal complement `(I - V V^T)` and preserves operator orthogonality under composition even across distinct hop bases (`UnionSubspaceCompiler`, rank up to `sum r_i`). Preservation of ambient Euclidean geometry does not by itself establish semantic entity invariance outside tested manifolds.

---

## 3. Final Banked Organ Inventory (Transit Greenfield I -> II)

All surviving computational mechanisms are banked as **scoped `DEV-ONLY` libraries (`crates/transit-ii-kernels` and GF-I `crates/transit-kernels`)** with zero unverified production claims:

| Organ | Source Location | Preserved Responsibility & Verified Envelope |
|---|---|---|
| `CenteredResidualTransport` | `crates/transit-ii-kernels/src/identity_residual.rs` | Selective orthonormal-subspace operator `(I - V V^T) + V K V^T` around centered anchor; avoids unconstrained affine identity collapse |
| `FactoredQueryCompiler` | `crates/transit-ii-kernels/src/identity_residual.rs` | Exact single-vector fusion `q_fused = normalize(x_hat + kappa * a_hat)` matching two-head ranking within `< 1e-12` (`3.7 us` warm p50 fusion step) |
| `SharedSubspacePath` | `crates/transit-ii-kernels/src/identity_residual.rs` | Compact exact multi-hop composition within shared rank-`r` basis `V` (`53,248 B` `f32`-equiv / `106,496 B` `f64` state; `153.9 us` cold 2-hop compile) |
| `UnionSubspaceCompiler` | `crates/transit-ii-kernels/src/identity_residual.rs` | Exact composition across heterogeneous hop bases `(V_i)` up to combined union rank `<= d` without `BiSubspaceTransport` contraction failure |
| `RelationalExitBand` | `crates/transit-ii-kernels/src/identity_residual.rs` | Query-exit modulation `(lambda_parallel vs lambda_perp)` via `apply_exit` separating relational channel gain from hop transport |
| `ConditionalGlsSelector` | `crates/transit-ii-kernels/src/conditional_gls.rs` | Budgeted dependence-aware probe subset selection (`conditional_gls_select`, `CandidateObs`, `ResidualCovarianceModel`, `GlsSelectionResult`; `150.1 us` warm p50 `7x8D`); conditional research algebra organ |
| `ImplicitPosteriorWoodbury` | `../transit-greenfield-01/crates/transit-kernels/src/info.rs` | Exact Woodbury posterior variance/covariance update kernel (alongside `ConditionalInnovationGls`, `cholesky_spd`, `logdet_from_chol`, `greedy_select_budgeted`) |
| `ObservabilityGramian` | `../transit-greenfield-01/crates/transit-kernels/src/spectral.rs` | Channel observability coverage & feasibility diagnostics (alongside `SpectralChannel`, `DenseMap`, `AffineTransport`) |

### Preserved Baselines & Diagnostics
- Exact symbolic rails & masking boundary controls (`gf2_observatory` + masked AST/Kammi evaluations).
- Mean-offset controls (`M0` / `M1_mean_offset`: competitive on `ast_sibling` and `kammi_produced_jina` at `0.704545` `R@10`).
- GF-I spectral channel census, station-notch projections, and empirical residual/error-taxonomy diagnostics.

### Archived Negative & Bounded Results (Preserved, Not Resurrected)
- **Expensive region descriptor retrieval (`RegionDescriptorF32` / `RegionDescriptorF16` in `../transit-greenfield-01/crates/transit-kernels/src/region.rs`):** Archived under GF-I `T07` measured boundary (`TQ4` exact single-vector scan beats region acquisition economics).
- **Uncontrolled `BiSubspaceTransport` (`U != V`):** Struct exists in `identity_residual.rs` as negative-control contrast; confirmed to violate contraction (`hop_op_norms > 2.07`, up to `> 2.4` in Stage I unit verification).
- **Global ambient orthogonal `R_0` alignment:** Archived (`0.000` `Hit@1` in Stage II fold control).
- **Domain-wide nuisance metric `W_metric` on mixed-domain multi-hop queries:** Archived (`M4_with_W_metric` generally underperformed `M4` without `W_metric` on mixed-domain folds).
- **Universal natural-text generalization claims:** Explicit negative/zero boundary (`GF-I eval_natural = 0.000`); do not extrapolate constructed observatory scores to unanchored natural prose.

---

## 4. Exploration Status

Active Transit exploratory research (`transit-greenfield-01` -> `transit-greenfield-02`) is hereby **CLOSED (`DEV-ONLY / SCOPED / PROPOSED`)** with surviving organs cleanly banked and all peer-review audit corrections attached append-only. No follow-on campaign or production integration is initiated by this closeout.
