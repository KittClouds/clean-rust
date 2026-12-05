# GENESIS-GEN · `GEN-04` V02.1 Supplementary Reporting Diagnostics Annex (`REPORTING_ONLY`)

**Annex ID:** `GEN_04_SUPPLEMENTARY_REPORTING_ANNEX_V01`  
**Authority:** `DESIGN_ONLY` / `REPORTING_ONLY` — **Strictly separated from primary `EXP-4D` inferential decisions (`GEN_04_V02_1_PROTOCOL_LOCK.json`)**  
**Prospective / Operational Status:** `prospective_consumed: false` | `no_primary_threshold_or_executable_changes: true`

---

## 1. Strict Separation & Scientific Claim Ceiling

1. **Non-Overriding Scope:** None of the diagnostics in this annex alter, replace, or override `GEN_04_V02_1_PROTOCOL_LOCK.json` co-primary superiority/MID/TOST tests (`H1`, `H2`), Holm-Bonferroni FWER `0.05` decisions, resource gates (`88.8 us` absolute / `<= 3.0x` scale ratio / `<= 2.0x` memory / `0` warm growth / `0` packing allocs), or Track II `kappa >= 0.70` / `span_iou >= 0.75` thresholds.
2. **Causal Isolation Claim Ceiling (`H2`):** In `H2` (`OPT-GEN` vs `OPT-DEV-POOLED`), both frozen configurations differ jointly by **`M05.2(w=6, b=0.85)` AND `M01.3.alpha` (`0.10` vs `0.25`)**. Accordingly, `H2` compares **complete frozen configurations** and **MUST NOT** be claimed to isolate the standalone causal contribution of `M05.2` (as already evidenced in Stage 2 `EXP-4C`, where `OPT-GEN` packed `+24` more foils than `OPT-DEV-POOLED` under `Tight` and `ItemStress`).

---

## 2. Mandatory Supplementary Track I & Track II Diagnostics Schedule

Every authorized qualification report must attach an explicit `supplementary_diagnostics` section containing:

1. **Companion Lower-Tail Quantiles (Track I `120` Worlds):** Alongside primary `CVaR_0.20` (`m = 24.0`), report family-level `min` (`WorstWorld`), `q05`, `q10`, `q25`, and `median` (`q50`) utility & completeness across all `6` contenders.
2. **Paired Cluster-Delta Shape & Tie Telemetry (`H1` and `H2`):** Report sample skewness of paired cluster deltas, exact tie counts (`|d_i| <= 1e-12`), zero-delta cluster counts, and marginal lower-tail (`<= q_0.20`) overlap counts between the compared arms.
3. **Full Family-Level & World-Level Outcome Ledger (`120` Worlds + `6` Track II Families):** Emit complete per-world (`world_id`, `axis`, `novelty_stratum`, `n_queries`) and per-family outcomes for completeness, active utility, `nDCG@10`, foil packing, stale exclusion, and `EXP-4C` 4-way delivery partitions (`A2`, `A4`, acquired-incomplete, not-acquired).
4. **Track II Per-Facet Annotation Agreement & Confusion Matrices:** Alongside aggregate Cohen's $\kappa$ and mean `span_iou`, report per-facet $\kappa$ and $2\times 2$ / $3\times 3$ annotator confusion matrices for:
   - Binary/3-level relevance grades (`0/1/2`);
   - `outcome_insufficient` and `ambiguous_flag`;
   - `requires_attachment` payload requirement;
   - Temporal validity (`active` vs `superseded` / `out_of_window`).
5. **Per-Arm Unjudged Rates at Dual Depths (`k = 10` & `k = 24`) + Packed Unjudged / Unresolved Counts:**
   - Report per-arm `unjudged_rate@10` and `unjudged_rate@24` over the returned menus;
   - Report exact counts of **unjudged packed items** inside fixed-budget packs (`N_packed_unjudged`) and **unresolved judgment/payload cases** (`n_unresolved_judgments`), paired with pessimistic (`unjudged = 0`) and optimistic (`unjudged = 2`) sensitivity bounds.
6. **Track II Descriptive Tail Isolation:** Report Track II (`6` natural-prose families) worst-family and lower-tail summaries **strictly as descriptive ecological-validity telemetry**, never pooled with or treated as confirmatory equivalents to Track I (`120` worlds).
7. **Supplementary Statistical Intervals (Clearly Labeled Diagnostic-Only):** Any additional interval estimator computed during post-hoc reporting (e.g., studentized / influence-function-scaled paired cluster `CVaR_0.20` CI) MUST be explicitly tagged `reporting_role: "SUPPLEMENTARY_DIAGNOSTIC_ONLY__DOES_NOT_REPLACE_PRIMARY_INFERENCE"`.
