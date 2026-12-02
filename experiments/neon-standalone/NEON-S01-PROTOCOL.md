# NEON-S01 — Amended Experimental Protocol: Constraint Release & Retrieval Ceiling

**Protocol ID:** `NEON-S01-PROTOCOL-v2` (Amends [NEON-S01-EXPERIMENTAL-DESIGN.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S01-EXPERIMENTAL-DESIGN.md) `863dcd7a...`, which is preserved untouched)  
**Authorization Status:** `NEON_S01_PROTOCOL_AMENDMENT_GO / NEON_S01_DEV_EXECUTION_CONDITIONAL_GO / NEON_S02_ALL_BRANCHES_HOLD / FRESH_QUALIFICATION_HOLD`  
**Custody Boundaries:** Zero `phoenix-native/` changes, zero protected `validation` / `HELD_OUT` / `WITNESS` access, zero neural training, zero Z-score/RRF/learned fusion.

---

## 1. Reference Parity Prerequisite (`S01-Step-1`)
- Verify [NEON-ARTIFACT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-ARTIFACT-MANIFEST.json) digests on disk (`s01_orig_ref_parity_audit.json`, SHA-256 `4cfd911d...`).
- Preserve the three-way parity distinction: (a) historical aggregate/per-corpus match across all `10,363` DEV queries (`0` diffs), (b) standalone fast-vs-naive parity (`0` mismatches), and (c) archived per-query records (`20`-case `revc_20case_repair_suite_details` `20/20`, while full `10,363` BEIR DEV `.jsonl` predictions were unavailable in the archive).

---

## 2. Clean `2 x 2` Factorial Constraint-Release Design (`Arms A–E`)

| Arm | Ranking Lock (`k_lock`) | `T4` Trigger (`l0_len < 10 \|\| top1_idf_cov < 0.85`) | Alternate Scale (`s`) | Causal Role |
| :--- | :--- | :--- | :--- | :--- |
| **A** | Incumbent literal `L0` | OFF | N/A | Lexical floor |
| **B** | `8` (Protected top-8 verbatim when `\|L0\|>=8`) | Enabled | `0.50` | Frozen historical reference (`It3_RevC`) |
| **C** | `0` (Disabled / Unlocked) | Enabled | `0.50` | Ranking freedom only ($\Delta_{\text{lock}} = C - B$) |
| **D** | `8` (Protected top-8) | Disabled (`Always`) | `0.50` | Candidate availability only ($\Delta_{\text{trigger}} = D - B$) |
| **E** | `0` (Disabled / Unlocked) | Disabled (`Always`) | `0.50` | Combined release ($\Delta_{\text{comb}} = E - B$; $\Delta_{\text{inter}} = E - C - D + B$) |

- **Fixed-Inventory Scale Sensitivity (Secondary Diagnostic):** Hold the exact materialized candidate inventory & eager guard-admitted status fixed across arms `C`, `D`, and `E` and sweep $s \in \{0.50,\, 0.75,\, 1.00\}$, reporting all settings equally without per-corpus tuning.
- **Natural vs. Fixed-Inventory Comparison:** Execute arms `A`–`E` both under actual lazy evaluation/pruning (`Natural`) and under a shared pre-evaluated guard-admitted inventory (`Fixed-Inventory`) so lazy-pruning side effects are cleanly separated from ranking behavior.

---

## 3. Candidate Visibility Ladder & Oracles (`F_100`, `F_1000`, `F_all`, `PreGuard_Oracle`, `G`)

Preserving actual operation sequence (`QpsIndex` literal & `A123` generation $\to$ posting-reachable candidate pools $\to$ route depth cutoffs $\to$ `RevC` guard filtering $\to$ deduplicated union $\to$ lazy pruning $\to$ top-$k$ output):

1. **`PreGuard_Oracle`**: Optimal permutation over `L0 ∪ A123` postings **before** `RevC` guard exclusion (quantifies relevant candidates dropped by `RevC` guards).
2. **`F_all` (Exhaustive Instrument ONLY)**: Complete posting-reachable, `RevC`-guard-admitted inventory (`maximum_candidate_pool = 256 >= 150`, zero truncation) minus zero-score padding.
3. **`F_1000`**: Depth-`1000` route-union ranking oracle (`maximum_candidate_pool = 1024`). On BEIR DEV (`522k` docs), explicitly reported as a **bounded depth-`1000` diagnostic**, NOT `F_all`.
4. **`F_100`**: Historical top-`100` route-union ranking oracle matching `M1` merge input depth ($U_C$).
5. **`G` (Exhaustive Instrument ONLY)**: Corpus-wide upper-bound permutation over all `150` judged document units ($U_D$).

---

## 4. Two Evaluation Regimes

### Regime 1: Dedicated Exhaustive Development Instrument (`150` Docs $\times$ `40` Queries = `6,000` Pairs)
- **Corpus:** [s01_exhaustive_corpus.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/instrument/s01_exhaustive_corpus.json) (`SHA-256: 91a005ca...`, `80` opened workspace excerpts + `70` controlled documentary contrast records).
- **Queries (`40` total across 7 primary strata):** `8` `low_zero_lexical_overlap`, `6` `high_overlap_distractor`, `6` `reversed_relational_role`, `6` `polarity_modality`, `6` `identifier_cross_notation`, `4` `ordinary_lexical`, `4` `complementary_evidence` ([s01_exhaustive_queries.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/instrument/s01_exhaustive_queries.json), `SHA-256: 3f8e735e...`).
- **Frozen Dual-Annotated Qrels (`0` unjudged pairs):** Graded independently against [s01_annotation_rubric.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/instrument/s01_annotation_rubric.md) (`63c4d8f4...`) by two arm-blind `research` subagents (`20.0%` duplicate overlap = `1,200` pairs -> `99.0%` grade agreement, QWK `0.9402`), disagreements preserved in [s01_annotation_disagreements.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/instrument/s01_annotation_disagreements.json) (`6e81fa6a...`) and locked in [s01_exhaustive_qrels_frozen.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/instrument/s01_exhaustive_qrels_frozen.json) (`39ac04b1...`).
- **Complementary Evidence (`Q37`–`Q40`):** Reported separately via component coverage and **joint-sufficiency rate** (`1` iff ALL required parts appear in top-$k$).

### Regime 2: Opened BEIR DEV (`10,363` Queries)
- Report **per-corpus** (`arguana`, `scidocs`, `trec-covid`, `quora`) **first**, **non-Quora combined second**, **macro-average third**, and **query-weighted pooled last**.
- Report known-qrel recall, **unjudged count & prevalence at `@10` / `@100`**, and explicit **pessimistic (`unjudged = 0`) vs. optimistic (`unjudged = max_grade`) DCG bounds**.

---

## 5. Headroom Decomposition & Preregistered Successor Branch Trigger

At primary cutoff **`@10`** (plus secondary `@5`, `@20`, `@100`) on the Exhaustive Instrument:

$$U_D - D_B = \underbrace{D_E - D_B}_{\text{constraint release}} + \underbrace{U_C - D_E}_{\text{ranking headroom}} + \underbrace{U_D - U_C}_{\text{discovery headroom}}$$

Normalized per query by $U_D = \text{DCG}@10(G)$ (with zero-denominator queries tracked explicitly):
$$H_R = \operatorname{mean}_q \frac{U_C - D_E}{U_D}, \qquad H_D = \operatorname{mean}_q \frac{U_D - U_C}{U_D}$$

**Preregistered `5 pp` Practical Dominance Margin (with trace & uncertainty interpretation):**
- `S02-A` if $H_D - H_R \ge 0.05$; `S02-B` if $H_R - H_D \ge 0.05$; `S02-C` if traces show structural/cross-chunk binding losses; `S02-D` if candidates are visible inside $C(q)$ but role/polarity/modality distractors defeat scoring; otherwise `NOT_DEMONSTRATED` / diagnostic review.
- **Stop after single S01 execution.** No `S02` execution is authorized without separate review.
