# NEON-STANDALONE · S02-B Fixed-Inventory Ranking & Cross-Channel Calibration Protocol

**Stage:** `NEON-S02-B` (Fixed-Inventory Ranking Research — Conditionally Unlocked by `NEON-S02-A-F01` Pass & Discovery Freeze)  
**Authorization:** Owner Directive `2026-11-24` (`S02_A_F01_COMPOSITION_VERIFICATION_GO / S02_B_DEV_CONDITIONAL_GO / S02_C_D_HOLD / NEURAL_TRAINING_HOLD / FRESH_QUALIFICATION_HOLD / PHOENIX_INDEPENDENT`)  
**Frozen Discovery Input:** `F01_MultiEnt_B20` ([NEON-S02-A-F01-FROZEN-DISCOVERY-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-A-F01-FROZEN-DISCOVERY-MANIFEST.json), [s02a_f01_frozen_discovery_inventory.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02a_f01_frozen_discovery_inventory.json))  
**Custody Invariant:** Zero candidate discovery changes, zero admission changes, zero index changes, zero additional query generation, zero neural training, zero learned rankers, zero relevance labels at inference, zero adaptive per-corpus or per-query weight tuning.

---

## 1. Scientific Question & Recomputed Preregistered Developmental Target

**Question:** How much of the information accessible within the frozen `F01_MultiEnt_B20` candidate inventory (`543` total candidates across `40` queries; mean `13.575`, `506` `hard_identity_eligible` + `37` `partial_entity_inspectable`) can be realized through inexpensive, deterministic ranking and cross-channel score calibration?

**Exact Preregistered Numerical Target (computed from frozen `F01_MultiEnt_B20` before `S02-B` execution):**
- **Frozen-Pool Normalized Oracle Capability (`Oracle_FixedPool`):** `92.7691%`
- **Historical Realized Reference (`B0_Orig_S01_Realized`, exact unchanged S01 `E`):** `69.4233%` (`raw_mean_dcg_e = 6.381102`, `raw_mean_dcg_g = 9.109101`)
- **Fixed-Pool Ranking Headroom ($H_R$):** `92.7691% - 69.4233% = 23.3458 pp`
- **Target Minimum Recovery (`1/3` of $H_R$):** **`+7.7819 pp`**
- **Target Normalized Realized DCG@10 ($Q_{\text{target}}$):** **`>= 77.2052%`**

**Co-Required Guardrails (Target is developmental, not a fresh qualification threshold):**
1. **Zero new hard-identity violations** (every arm audits hard-identity eligibility in top-10, explicitly reporting any `partial_entity_inspectable` candidates ranked in top-10 and verifying zero explicit identity violations).
2. **No aggregate regression on designated semantic negative controls**, plus explicit separate reporting of every single semantic distractor family (`role_reversal`, `contradiction`, `modality_difference`, `scope_difference`) so no semantic failure is concealed by aggregate DCG gains.
3. **Operation-aware contradiction accounting:** Do NOT treat all `contradiction`-tagged documents as irrelevant — evaluate them strictly against `requested_operation` and committed reference grades (`grade > 0` vs `grade == 0`).

---

## 2. Precommitted Ranking Arms (Identical Fixed Candidate Inventory)

Every executable fixed-pool arm receives the **exact identical candidate set `P(q)`** materialized in `s02a_f01_frozen_discovery_inventory.json` (verified by a mandatory Fixed-Inventory Parity Receipt). Deterministic tie-breaking across all arms: descending primary score, then `hard_identity_eligible` before `partial_entity_inspectable`, then ascending `doc_idx`.

| Arm ID | Category | Exact Precommitted Scoring / Ordering Formula | Missing-Route Score Convention |
| :--- | :--- | :--- | :--- |
| **`B0_Orig_S01_Realized`** | Original S01 realized reference *(historical baseline, S01 pool only)* | Exact unchanged S01 `E` ordering (`s01_e_ranked_indices`) | N/A (original S01 output preserved separately) |
| **`B0_FixedPool_S01_Tail`** | Historical S01 ordering over fixed pool | All `d in P(q)` that appeared in S01 `E` keep exact ascending `e_rank`; newly discovered `d in P(q) \ E` appended in deterministic ascending `doc_idx` order | Newly discovered docs placed after S01 `E` |
| **`B1_CharNgram`** | Single-channel surface reference | Exact descending `char_ngram_cosine` (`char_wb` 3–5 TF-IDF cosine) | Zero missing scores (defined for every `d in P(q)`) |
| **`B2_BM25F_FullPool`** | Complete fixed-pool lexical BM25F | Exact QPS V2.01 BM25F score (`bm25f_fullpool_zero_floor_score`, unmodified QPS scorer with `coverage_floor=0.0` restricted strictly to `P(q)`) | `0.0` for zero literal token overlap |
| **`B2b_BM25F_DefaultFloor`** | Default-floor QPS diagnostic | Exact `bm25f_default_floor_score` (`coverage_floor=0.20`) over `P(q)` | `0.0` when below QPS `0.20` floor |
| **`B3_RRF_3Way`** | Fixed Reciprocal Rank Fusion (primary RRF) | $\frac{1}{60 + r_{\text{L0}}(d)} + \frac{1}{60 + r_{\text{A123}}(d)} + \frac{1}{60 + r_{\text{Char}}(d)}$ using fixed-pool relative ranks (1-based within `P(q)`) for `L0`, `A123` (admitted only), and `CharNgram` | Missing route contributes `0.0` |
| **`B3b_RRF_E_Char`** | Fixed 2-way RRF diagnostic | $\frac{1}{60 + r_{\text{E}}(d)} + \frac{1}{60 + r_{\text{Char}}(d)}$ using fixed-pool relative ranks for `E` and `CharNgram` | Missing `E` route contributes `0.0` |
| **`B4_MinMax_Equal`** | Fixed normalized-score fusion (primary) | $0.50 \cdot \tilde{s}_{\text{BM25F}}(d) + 0.50 \cdot \tilde{s}_{\text{Char}}(d)$, where $\tilde{s}(d) = \frac{s(d) - s_{\min}}{s_{\max} - s_{\min}}$ over `P(q)` (`0.0` if $s_{\max} = s_{\min}$) using `bm25f_fullpool_zero_floor_score` and `char_ngram_cosine` | `0.0` before min-max normalization |
| **`B4b_ZScore_Equal`** | Fixed z-score calibration diagnostic | $0.50 \cdot \text{clip}(z_{\text{BM25F}}(d), -3, 3) + 0.50 \cdot \text{clip}(z_{\text{Char}}(d), -3, 3)$ over `P(q)` (`0.0` if $\sigma < 10^{-9}$) | `0.0` before z-score standardization |
| **`B5_DetLexStruct`** | Deterministic lexical + structural features | Fixed positive linear sum (zero training, zero labels):<br>$0.30\,\tilde{s}_{\text{BM25F}} + 0.30\,\tilde{s}_{\text{Char}} + 0.15\,\text{idf\_cov}(q,d) + 0.10\,\text{bigram\_prox}_6(q,d) + 0.05\,\text{title\_idf\_cov}(q,d) + 0.10\,\mathbb{I}[\text{hard\_identity\_eligible}]$ | Missing BM25F = `0.0`; zero content tokens $\Rightarrow 0.0$ |
| **`B6_Random_Control`** | Chance-level fixed-pool control | Deterministic `splitmix64` random permutation (`seed = 20261124`): reports both exact 100-trial mean across seeds `20261124 + t` (`t=0..99`) and single-seed `t=0` realization | Uniform random over `P(q)` |
| **`Oracle_FixedPool`** | Grade-optimal fixed-pool oracle | Descending true relevance grade (`3 -> 2 -> 1 -> 0`) over `P(q)` | Analytical ceiling only |

---

## 3. Evaluation Endpoints, Residual Semantic Failure Ledger, & Conditional `S02-D` Trigger

- **Primary Endpoint:** Normalized realized DCG@10 on the sealed `150 × 40` exhaustive DEV instrument (`2,000`-resample paired bootstrap 95% CIs vs `B0_Orig_S01_Realized`, `B0_FixedPool_S01_Tail`, and `B6_Random_Control`, `seed = 0x9e3779b97f4a7c15`).
- **Secondary Endpoints:** Raw DCG & nDCG at `@5, @10, @20, @100`; Hit@1/5/10; **high-relevance (`grade >= 2`) metrics reported separately from peripheral `grade == 1`** (respecting the S01 annotation agreement boundary); all `7` strata; authentic (`80`) vs controlled (`70`); rank displacement & pairwise win/tie/loss vs `B0`; top-10 hard-identity vs partial-entity counts; semantic distractor intrusions at top-10 by family (`role_reversal`, `contradiction` [split by `grade==0` vs `grade>0` + `requested_operation`], `modality_difference`, `scope_difference`); candidate utilization & redundancy; complementary component coverage & joint sufficiency (`Q37–Q40`); per-arm ranking latency, end-to-end discovery+ranking latency, and fixed Windows RSS/PeakRSS.
- **Residual Semantic Failure Ledger (`results/s02b_semantic_failure_ledger.json`):** For the top-performing deterministic arm, enumerate every query where BOTH a relevant candidate (`grade > 0`) AND an irrelevant semantic distractor (`grade == 0` with `role_reversal`, `contradiction`, `modality_difference`, `scope_difference`, or wrong-entity/high-overlap distractor) are visible in `P(q)` and the distractor outranks a visible relevant candidate (or intrudes into top-5/top-10). Classify each residual failure across:
  1. `predicate_direction`
  2. `negation_scope`
  3. `modality`
  4. `entity_or_identifier_binding`
  5. `temporal_or_operational_scope`
  6. `missing_decision_surface_information`
- **Stop Condition:** Stop cleanly at `NEON-S02-B` closeout. `S02-C`, `S02-D`, neural training, and fresh qualification remain on **HOLD**.
