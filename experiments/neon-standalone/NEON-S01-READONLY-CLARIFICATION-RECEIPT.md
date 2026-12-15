# NEON-S01 — Read-Only Clarification Receipt

**Status:** Read-only post-closeout reconciliation (`s01_rerun: false`). Zero S00 or S01 artifacts modified.  
**Source Data:** [s01_dev_campaign_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s01_dev_campaign_results.json) (`SHA-256: f874efba0480b1e622a9f514212fd3f8e330f7523711fbb1244a07ff8f313a5e`)  
**Machine-Readable Receipt:** [s01_readonly_clarification.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s01_readonly_clarification.json) (`SHA-256: dbbc64f439d6757f1e271a0c4c254eb4a95654d52b3676cf613a1e257cf28328`)

---

## 1. Direct Paired Bootstrap Confidence Interval for $H_D - H_R$ (`@10`)
Computed directly over per-query paired differences $d_i = \frac{U_D(i) - U_C(i)}{U_D(i)} - \frac{U_C(i) - D_E(i)}{U_D(i)}$ across all `40` exhaustive queries (`2,000` deterministic resamples):
- $H_R$: **`12.10%`** (`95% CI [7.24%, 17.42%]`)
- $H_D$: **`18.48%`** (`95% CI [10.98%, 26.77%]`)
- **Direct Paired $H_D - H_R$:** **`+6.38 pp`** (**`95% CI [-3.75 pp, +16.98 pp]`**)
- **Interpretation:** The point estimate meets the preregistered `>= 5.0 pp` practical developmental branch trigger (`S02-A` GO), while the `95%` interval crosses zero (`N = 40` queries), establishing a developmental discovery priority rather than universal statistical dominance.

## 2. Reviewer Agreement & Annotation-Stratum Coverage
- **Duplicate Overlap Slice:** `Q17–Q24` (`8` queries $\times$ `150` docs = `1,200` duplicate pairs, `20.0%` of `6,000`).
- **Strata Covered in Duplicate Slice:** `reversed_relational_role` (`4` queries) and `polarity_modality` (`4` queries). Five strata (`complementary_evidence`, `high_overlap_distractor`, `identifier_cross_notation`, `low_zero_lexical_overlap`, `ordinary_lexical`) were single-annotated and therefore do not have measured inter-rater agreement.
- **Preserved Agreement Metrics:**
  - Raw overall grade agreement: **`99.00%`** (`1,188 / 1,200`)
  - Unweighted Cohen's $\kappa$: **`0.7741`**
  - Quadratic weighted $\kappa$: **`0.9402`**
  - **High-relevance (`grade >= 2`) positive agreement:** **`10 / 10` (`100.00%`)** exact grade match
  - **All positive (`grade > 0`) union agreement:** **`21 / 33` (`63.64%`)** both non-zero and exact grade match (all `12` grade disagreements were strictly `1` vs `0` peripheral background excerpts).

## 3. Inventory Nesting, Guard Units, and Raw-vs-Normalized Decomposition
- **Exhaustive Corpus Nesting (`40 / 40` queries pass):** `F_100 <= F_all <= PreGuard <= 150` and `E <= F_100 <= G` verified on every query with `0` violations. Because `QpsConfig::maximum_candidate_pool = 256 >= 150`, no shared capacity cap can silently truncate `F_all` on the exhaustive corpus. On BEIR DEV, `F_100` uses `pool = 256` and `F_1000` uses `pool = 1024` (bounded depth-1000 diagnostic, not `F_all`).
- **Guard-Exclusion Unit:** All reported `24` guard-excluded relevant counts refer strictly to **`(query, doc)` hits** across **`12` affected queries**.
- **Raw Gap vs. Normalized Headroom Distinction (`@10`):** `40.84%` (`0.6551 / 1.6043` raw DCG@10, `PreGuard - F_all`) and `59.16%` (`0.9491 / 1.6043`, `G - PreGuard`) decompose the **raw mean DCG@10 discovery gap (`1.6043`)**, distinct from the **query-normalized mean discovery headroom $H_D = 18.48\%$**.
