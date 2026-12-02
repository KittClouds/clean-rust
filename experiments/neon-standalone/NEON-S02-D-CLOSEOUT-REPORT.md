# NEON-STANDALONE · S02-D Closeout Report (Relational Observation & Semantic Discrimination)

**Stages Covered:** `NEON-S02-D1` (Visibility Audit, Targeted Analytical Oracles, & Frozen Relational Observation Ladder) + `NEON-S02-D2` (Conditional Inference-Only Bounded Ranking Intervention)  
**Authorization:** Owner Directive `2026-11-24` + Second-Scientist Review Amendment (`AMD-01`..`AMD-06`)  
**Proposed Disposition:** **`NEON_S02_D1_D2_COMPLETE / INFERENCE_ONLY_ZERO_SHOT_NEURAL_CLOSED_NEGATIVELY / DET_REL_CUES_MODEST_PARTIAL_GAIN_BELOW_TARGET / ORACLE_B_SUPPORTS_SCOPED_LEARNED_READOUT_PROPOSAL_S02_D3_HOLD`**  
**Custody Invariants:** Strictly opened `DEVELOPMENT` material only; `0` Phoenix edits; `0` modifications to S00/S01/S02-A/S02-A-F01/S02-B; `0` neural training or learned ranker fitting; `0` eligibility promotions; stopped cleanly at `S02-D` closeout.

---

## Executive Summary

`NEON-S02-D` evaluated whether inference-only relational observation (deterministic CPU rules, frozen `UltraBERT-150M` native MLM cloze, and frozen `LFM3-1.7B-Base` native causal-LM conditional likelihood) can resolve visible semantic inversions across all `543` frozen `(query, doc)` candidate instances of `F01_MultiEnt_B20` against BOTH frozen deterministic references (`B3_RRF_3Way = 78.3574%` and `B5_DetLexStruct = 77.9612%`).

**Five decisive findings close `NEON-S02-D`:**

1. **Targeted Analytical Oracles Decomposed the `14.41 pp` Residual Gap Above `B3`:**
   - Complete fixed-pair inventory `P_q` across all `40` queries contains **`98` relevant-vs-semantic-distractor pairs across `21` queries** (`scope_difference`: `54`, `role_reversal`: `18`, `contradiction`: `14`, `modality_difference`: `12`; `B3 = 40/98` inversions, `B5 = 43/98`).
   - **Pure semantic-distractor inversion repair (`Oracle_A2`, `0` cycles)** is **oracle-capped at `+3.21 pp` (`81.57%`) over `B3`** (`+2.25 pp` body-only resolvable) and **`+6.71 pp` (`84.67%`) over `B5`** — proving that demoting tagged distractors alone over `B3` cannot mathematically reach the initial `+4.80 pp` (`83.16%`) target.
   - **Full 3-tier typed relationship compatibility (`Oracle_B`: `compatible > neutral/unrelated > incompatible_distractor`, zero use of grade `3/2/1`)** reaches **`88.65%` (`+10.30 pp`) over `B3`** and **`89.66%` (`+11.70 pp`) over `B5`**, leaving only `4.12 pp` (`3.11 pp` over `B5`) of within-relevant grade ordering to `Oracle_C` (`92.77%`).
2. **Visibility Audit Reclassified `Q13` and Exposed a Genuine `FF-UB-30` Single-Pair Boundary on `Q16/Q18/Q20`:**
   - The `4` `Q13` cases were **not** missing decision-surface information — visible text clearly distinguishes unrelated excerpts (e.g., `DOC-057` `TERMINAL_09`) from visible `DOC-102`/`DOC-018` stating the Iteration 1 `+3` ceiling.
   - Conversely, **`3` open factual-direction falsehoods (`Q16/DOC-114`, `Q18/DOC-118`, `Q20/DOC-122`) ARE genuinely underdetermined from single-pair `body_only`** (open `"which direction / does A or B"` queries where distractor bodies assert the opposite factual direction, while fixture titles `"Inverted ..."` leak the label unless controlled).
3. **Both Native Zero-Shot Frozen Neural Observers FAILED the `S02-D1` Gate and Failed End-to-End `S02-D2`:**
   - **`UltraBERT-150M` Zero-Shot MLM (`130.4 ms` GPU/query, `1,080 MiB` VRAM):** `23.47%` (`23/98`) on `P_q` — **worse than matched `RandomInit` (`46.94%`)**, `32.7%–35.7%` presentation flip rates, extreme `[CLS]` anisotropy (`0.000363` mean cosine distance on `P_q` vs `0.6550` random), and **`-6.98 pp [-11.47, -2.81]`** end-to-end regression (`71.38%` vs `B3` `78.36%`, worse than random init `73.95%`).
   - **`LFM3-1.7B-Base` Zero-Shot LLR (`448.6 ms` GPU/query, `4,794 MiB` VRAM):** `35.71%` (`35/98`) on `P_q` — **below matched `RandomInit` (`40.82%`)**, `50.0%` `DocFirst` flip rate, **`100.0%` pairwise `(A, B)` vs `(B, A)` position flip rate** (always predicts `" A"`), and **`-0.40 pp [-2.90, +2.16]`** (`77.96%`) vs `B3`. However, `LFM3` *did* beat its matched random control in `S02-D2` by **`+6.91 pp [+2.17, +12.15]`**, reached `59.18%` order-debiased pairwise `body_only` accuracy once the `" A"` prior was cancelled, and retained `0.0558` `L15_end` cosine separation on `P_q` — demonstrating latent pretrained representation signal that raw uncalibrated prompting cannot read out cleanly.
4. **Deterministic CPU Relational Rules (`OBS_DetRelRules`) Passed `S02-D1` and Produced Modest Partial Gains Below Target in `S02-D2`:**
   - `OBS_DetRelRules` achieved `66.33%` (`65/98`) on `P_q` (`64.29%` `body_only`, `70.24%` `body_only_resolvable`).
   - Under strict abstention (`D2_DetRel_PureCues_Abstain_Over_B3`, abstaining on `77.72%` of candidates, `1.45 ms` CPU/query), realized DCG@10 rose to **`79.87%`** (**`+1.51 pp [-0.17, +4.35]`** vs `B3`, **`+1.91 pp [-3.45, +7.47]`** vs `B5`), cutting full-pool `P_q` inversions **`40 -> 35`** (`7` corrected, `2` new), cutting **`top1` semantic interference `11 -> 4` (`-63.6%`)**, lifting `G>=2` (`80.52% -> 82.10%`) and `authentic_80` (`34.82% -> 35.86%`; `BodyOnly` `37.82%`), preserving `4/4` relevant contradictions and `0` new identity violations — yet remaining well below the `+4.80 pp` (`83.16%`) target and repairing **`0/13` `role_reversal` inversions**.
5. **Clear Readout-Training Boundary Established:** Neither zero-shot neural prompting nor hand-coded lexical cues can access the `+10.30 pp` (`Oracle_B`) typed compatibility ceiling or resolve `role_reversal` (`13/18` inverted across every executable arm). A separately authorized, leakage-free **Learned Relational Readout Proposal (`NEON-S02-D3`, HOLD)** is returned in Section 7.

---

## 1. Frozen-Parent Integrity & Exact Unrounded S02-B Accounting (`AMD-01`)

Verified in [s02d_frozen_parent_integrity_receipt.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d_frozen_parent_integrity_receipt.json) (`all_parent_hashes_intact = true`, `phoenix_diff_count = 0`):
- `B0_Orig_S01_Realized`: `69.4233%` · `B0_FixedPool_S01_Tail`: `72.6528%` (`auth80 = 37.5572%`)
- `B3_RRF_3Way`: **`78.3574%`** (`auth80 = 34.8220%`) · `B5_DetLexStruct`: **`77.9612%`** (`auth80 = 38.3857%`) · `Oracle_C`: `92.7691%`
- Combined historical gain (`B3 − B0_Orig`): `+8.9341 pp [+2.6340, +16.7474]` (`38.27%` of `23.3458 pp`)
- **Strict fixed-inventory ranking gain (`B3 − B0_FixedPool`):** **`+5.7046 pp [+0.4942, +11.5328]`** (`28.36%` of `20.1164 pp`)
- **Strict fixed-inventory ranking gain (`B5 − B0_FixedPool`):** **`+5.3085 pp [+1.9226, +9.8564]`**
- Direct paired `B3 − B5`: `+0.3962 pp [-4.2482, +5.2288]` · Inherited `L0` `StrictRevB` audit failures: `170` (preserved explicitly).

---

## 2. Semantic Inversion Visibility Audit & Targeted Analytical Oracles (`AMD-02`, `AMD-03`)

Artifacts: [s02d1_inversion_and_visibility_audit.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d1_inversion_and_visibility_audit.json) · [s02d1_targeted_oracles.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d1_targeted_oracles.json).

| Targeted Analytical Oracle (`0` cycles across all runs) | Over `B3` (`78.36%`) | $\Delta$ vs `B3` `[95% CI]` | Rem. `P_q` Inv. | Over `B5` (`77.96%`) | $\Delta$ vs `B5` `[95% CI]` |
| :--- | ---: | :--- | ---: | ---: | :--- |
| `Oracle_A1b` (Orig 22, body-only resolvable, excl. Q13 & Q16/18/20) | `80.60%` | `+2.25 pp [+0.41, +5.18]` | `13/98` | `—` | `—` |
| `Oracle_A2` (Complete 40-query `P_q` tagged semantic repair) | **`81.57%`** | **`+3.21 pp [+0.76, +6.67]`** | **`0/98`** | **`84.67%`** | **`+6.71 pp [+2.75, +11.21]`** |
| `Oracle_A2` (Body-only resolvable `P_q` repair) | `80.60%` | `+2.25 pp [+0.41, +5.18]` | `12/98` | `83.87%` | `+5.91 pp [+2.03, +10.49]` |
| `Oracle_A1c` (All 22 orig ledger incl. `Q13` topical irrelevance) | `82.15%` | `+3.79 pp [+1.12, +7.39]` | `1/98` | `—` | `—` |
| `Oracle_A2` by family (`scope / role / mod / contr`) | `+1.73 / +0.97 / +0.31 / +0.21 pp` | — | — | — | — |
| **`Oracle_B` (3-tier typed relation `compatible > neutral > incomp`)** | **`88.65%`** | **`+10.30 pp [+6.14, +15.00]`** | **`0/98`** | **`89.66%`** | **`+11.70 pp [+6.59, +17.09]`** |
| `Oracle_C` (Complete fixed-pool relevance oracle) | `92.77%` | `+14.41 pp [+8.84, +20.59]` | `0/98` | `92.77%` | `+14.81 pp` |

---

## 3. `S02-D1` Frozen Relational Observation Ladder & Presentation Controls (`AMD-04`)

Artifacts: [s02d1_observation_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d1_observation_results.json) · [s02d1_observer_scores.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d1_observer_scores.json) (`repeatability_max_abs_diff = 0.0`, `0` truncations across all `543` pairs).

| Observer Interface (`P_q` = `98` fixed pairs) | All `98` Acc (`Wins`) | `body_only` Resolvable (`84`) | Open-Dir (`14`) | `B3`-Inv (`40`) | `B3`-Corr Pres (`58`) | By Family (`R / C / M / S`) | `S02-D1` Gate |
| :--- | ---: | ---: | ---: | ---: | ---: | :--- | :--- |
| **`OBS_DetRelRules` (`Title+Body`)** | **`66.33%` (`65`)** | **`70.24%`** | `42.86%` | `40.00%` | `84.48%` | `.50 / .71 / .58 / .72` | **PASS** |
| **`OBS_DetRelRules` (`BodyOnly`)** | **`64.29%` (`63`)** | **`69.05%`** | `35.71%` | `37.50%` | `82.76%` | `.44 / .71 / .67 / .69` | **PASS** |
| `OBS_TokenPosFeatures` (`Title+Body / BodyOnly`) | `56.12% / 53.06%` | `61.90% / 59.52%` | `21.4% / 14.3%` | `30.0% / 27.5%` | `74.1% / 70.7%` | `.33 / .64 / .67 / .59` | Control |
| `OBS_UltraBERT_ZeroShot_MLM` (`Primary / BodyOnly`) | **`23.47% / 23.47%`** | `20.24% / 27.38%` | `42.9% / 0.0%` | `27.5% / 25.0%` | `20.7% / 22.4%` | `.50 / .00 / .17 / .22` | **FAIL** |
| `OBS_UltraBERT_RandomInit_MLM` (`Primary / BodyOnly`) | `46.94% / 52.04%` | `53.57% / 59.52%` | `7.1% / 7.1%` | `27.5% / 32.5%` | `60.3% / 65.5%` | `.17 / .43 / .17 / .65` | Control |
| `OBS_UltraBERT_JointQDCos_Diag` (`Frozen / Random`) | `37.76% / 46.94%` | `42.86% / 51.19%` | `7.1% / 21.4%` | `22.5% / 32.5%` | `48.3% / 56.9%` | `.17 / .29 / .08 / .54` | Diag |
| `OBS_LFM3_ZeroShot_LLR` (`Primary / BodyOnly`) | **`35.71% / 36.73%`** | `36.90% / 36.90%` | `28.6% / 35.7%` | `30.0% / 35.0%` | `39.7% / 37.9%` | `.33 / .29 / .17 / .43` | **FAIL** |
| `OBS_LFM3_ZeroShot_DocFirst / AltTrueFalse` | `51.02% / 35.71%` | `52.38% / 33.33%` | `42.9% / 50.0%` | `45.0% / 37.5%` | `55.2% / 34.5%` | `.50 / .79 / .42 / .46` | Control |
| `OBS_LFM3_RandomInit_LLR` (`Primary / BodyOnly`) | `40.82% / 36.73%` | `38.10% / 32.14%` | `57.1% / 64.3%` | `45.0% / 47.5%` | `37.9% / 29.3%` | `.56 / .50 / .17 / .39` | Control |
| `OBS_LFM3_Pairwise_AB_vs_BA` *(debiased avg)* | `58.16%` (`BO: 59.18%`) | — | — | — | — | `100%` raw `A/B` flip! | Control |

**Presentation Sensitivity Summary:**
- `UltraBERT`: `Primary vs BodyOnly` flip = `32.65%`, `DocFirst` flip = `35.71%`, `TrueFalse` flip = `30.61%`; joint `[CLS]` cosine dist on `P_q` = **`0.000363`** (vs `0.6550` random).
- `LFM3`: `Primary vs BodyOnly` flip = `17.35%`, `DocFirst` flip = **`50.00%`**, `AltTrueFalse` flip = `36.73%`, pairwise `(A, B)` vs `(B, A)` flip = **`100.00%`** (`ab = 1.0`, `ba = 0.0`, `order_consistent = 0.0`); `L15_end` cosine dist on `P_q` = `0.055844` (vs `0.4952` random).

---

## 4. `S02-D2` Conditional Bounded Ranking Intervention & Semantic Regression Ledger (`AMD-01`, `AMD-02`, `AMD-05`)

Artifact: [s02d2_intervention_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d2_intervention_results.json). Zero candidate changes, zero new hard-identity violations, zero eligibility promotions across all arms.

| Arm (`543` Frozen Candidates) | Norm DCG@10 | $\Delta$ vs `B3` `[95% CI]` | $\Delta$ vs `B5` | `Orig11` / `Rem29` | `G>=2` / `G1` | `P_q` Inv (`/98`, `Top1`, `Fix/New`) | `P_q` By Fam (`R/C/M/S`) | `Auth80` (`Contrib / Sub-nDCG`) | Rel Contr (`/4`) |
| :--- | ---: | :--- | ---: | :--- | :--- | :--- | :--- | :--- | ---: |
| `B3_RRF_3Way` | `78.36%` | `0.00 pp` | `+0.40 pp` | `70.09% / 81.49%` | `80.52% / 25.97%` | `40` (`11`, `0/0`) | `13 / 6 / 8 / 13` | `34.82% / 51.58%` | `4/4` |
| `B5_DetLexStruct` | `77.96%` | `-0.40 pp [-5.23, +4.25]` | `0.00 pp` | `73.21% / 79.76%` | `79.88% / 31.47%` | `43` (`15`, `3/6`) | `13 / 6 / 8 / 16` | `38.39% / 56.39%` | `4/4` |
| **`D2_DetRel_PureCues_Abstain_Over_B3`** | **`79.87%`** | `+1.51 pp [-0.17, +4.35]` | `+1.91 pp` | **`76.23% / 81.25%`** | **`82.10% / 26.86%`** | **`35` (`4`, `7/2`)** | **`13 / 5 / 7 / 10`** | `35.86% / 51.59%` | **`4/4`** |
| `D2_DetRel_BodyOnly_Over_B3` | `79.82%` | `+1.46 pp [-0.45, +4.51]` | `+1.86 pp` | `75.34% / 81.52%` | `81.97% / 27.57%` | `35` (`4`, `7/2`) | `13 / 5 / 6 / 11` | **`37.82%` / `51.62%`** | `4/4` |
| `D2_DetRel_Blend_Over_B3` | `79.52%` | `+1.17 pp [-1.23, +4.29]` | `+1.56 pp` | `76.17% / 80.79%` | `81.42% / 27.99%` | `35` (`4`, `7/2`) | `13 / 5 / 7 / 10` | `36.79% / 51.62%` | `4/4` |
| `D2_DetRel_Blend_Over_B5` | `78.25%` | `-0.11 pp [-5.03, +4.60]` | `+0.29 pp` | `74.32% / 79.74%` | `80.01% / 32.28%` | `40` (`9`, `6/6`) | `13 / 5 / 8 / 14` | **`39.44% / 57.99%`** | `4/4` |
| `D2_UltraBERT_ZeroShot_Over_B3` *(fail)* | **`71.38%`** | **`-6.98 pp [-11.47, -2.81]`** | `-6.58 pp` | `68.32% / 72.54%` | `72.32% / 25.74%` | `45` (`11`, `4/9`) | `13 / 8 / 8 / 16` | `37.08% / 48.90%` | `4/4` |
| `D2_UltraBERT_RandomInit_Over_B3` | `73.95%` | `-4.40 pp [-8.45, -0.13]` | `-4.01 pp` | `63.79% / 77.81%` | `74.82% / 26.86%` | `42` (`11`, `5/7`) | `13 / 6 / 8 / 15` | `37.60% / 51.04%` | `3/4` |
| `D2_LFM3_ZeroShot_Over_B3` *(fail)* | `77.96%` | `-0.40 pp [-2.90, +2.16]` | `0.00 pp` | `73.77% / 79.55%` | `80.20% / 24.69%` | `44` (`8`, `6/10`) | `13 / 9 / 8 / 14` | `34.19% / 51.21%` | `4/4` |
| `D2_LFM3_RandomInit_Over_B3` | `71.05%` | `-7.31 pp [-12.37, -2.99]` | `-6.91 pp` | `57.59% / 76.15%` | `71.60% / 24.68%` | `51` (`16`, `7/18`) | `14 / 9 / 11 / 17` | `39.23% / 52.41%` | `4/4` |

- Paired neural vs random controls in `S02-D2`: `UltraBERT_ZeroShot − RandomInit = -2.57 pp [-8.08, +2.54]`; `LFM3_ZeroShot − RandomInit = +6.91 pp [+2.17, +12.15]`.
- Abstention rate of `D2_DetRel_PureCues_Abstain`: **`77.72%`** (`422 / 543` candidates untouched, preserving `B3` verbatim on unresolved candidates).

---

## 5. Resource Frontier (`AMD-06` — Measured Joint vs Summed Component Medians)

| Stage / Observer (`13.58` mean cands/query) | Device | Measured Joint Per-Query Median | Summed Unbatched (`13.58×`) Estimate | Peak GPU VRAM Alloc / Res | Host Process Peak RSS |
| :--- | :--- | ---: | ---: | :--- | ---: |
| Frozen CPU Stack (`F01_MultiEnt_B20` + `B3_RRF_3Way`) | CPU | **`0.514 ms`** | `0.514 ms` | `0.0 MiB` | `111.75 MiB` (`F01`) / `25.70 MiB` (`B3`) |
| `+ D2_DetRel_PureCues_Abstain` | CPU | **`1.961 ms`** (`+1.447 ms` cues) | `2.16 ms` | `0.0 MiB` | `26.52 MiB` |
| `+ OBS_UltraBERT_ZeroShot_MLM` (`bs = 8`) | RTX 3080 | **`130.42 ms`** *(observer only)* | `771.91 ms` (`56.86 ms × 13.58`) | `1,079.9 / 3,714.0 MiB` | `1,946.3 MiB` |
| `+ OBS_LFM3_ZeroShot_LLR` (`bs = 8`) | RTX 3080 | **`448.59 ms`** *(observer only)* | `1,191.65 ms` (`87.78 ms × 13.58`) | `4,793.6 / 9,332.0 MiB` | `5,233.9 MiB` |

---

## 6. Updated Realized-vs-Oracle Capability Budget (`150 × 40`, `@10`)

| System | Realized Norm DCG@10 | Gap to `Oracle_A2` (`81.57%`) | Gap to `Oracle_B` (`88.65%`) | Gap to `Oracle_C` (`92.77%`) | Discovery Gap ($H_D$) |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `S01` (`E`) | `69.42%` | `12.15 pp` | `19.23 pp` | `23.35 pp` | `18.48 pp` |
| `S02-B` (`F01_MultiEnt_B20` + `B3_RRF_3Way`) | `78.36%` | `3.21 pp` | `10.30 pp` | `14.41 pp` | `7.23 pp` |
| `S02-D2` (`B3` + `DetRel_PureCues_Abstain`) | **`79.87%`** | `1.70 pp` | `8.78 pp` | `12.90 pp` | `7.23 pp` |

---

## 7. Separately Scoped Learned Relational Readout Proposal (`NEON-S02-D3` — HOLD Pending Owner Authorization)

**Why a learned readout is justified now (and why zero training was executed here):**
1. `Oracle_B` proves `+10.30 pp` (`88.65%`) over `B3` (`+11.70 pp` over `B5`) is available from typed relationship compatibility `Z(q,d)` + operation-conditioned selection `F(Z, o(q))`.
2. Zero-shot frozen prompting of both `UltraBERT-150M` (`-6.98 pp`) and `LFM3-1.7B-Base` (`-0.40 pp`) failed cleanly, while `LFM3` beat its random-weight control by `+6.91 pp [+2.17, +12.15]` and preserved `0.0558` `L15_end` separation (`59.18%` debiased pairwise) — repeating the exact `FF-UB-26/27` readout-accessibility lesson.
3. Deterministic lexical rules (`DetRel_PureCues`) achieved only `+1.51 pp` (`79.87%`, CI crosses zero) and repaired `0/13` `role_reversal` inversions.

**Proposed Scope for Owner Review (`NEON-S02-D3`, Strictly HOLD):**
- **Frozen Backbones Only (ZERO backbone fine-tuning):** Extract joint `(query, doc)` span-aligned hidden states from pinned frozen `LFM3-1.7B-Base` (`L14_conv + L15_global`) and `UltraBERT-150M` (plus matched random-weight backbones as controls).
- **Strict Anti-Overfitting Training Isolation:** Train a small linear / 2-layer MLP relational readout predicting typed `Z(q,d)` (`compatible`, `role_reversal`, `contradiction`, `modality_difference`, `scope_difference`, `unrelated`) **exclusively on independent, externally constructed synthetic/NLI contrast pairs (ZERO contact with the 40 opened DEV queries or 150 DEV docs during training or hyperparameter selection!)**.
- **Zero-Shot Transfer Evaluation on Frozen `F01_MultiEnt_B20` (`543` pairs):** Evaluate strictly against `B3_RRF_3Way` (`78.36%`), `B5_DetLexStruct` (`77.96%`), and `D2_DetRel_PureCues` (`79.87%`), requiring `>= 83.16%` (`+4.80 pp`), reduction of `role_reversal` inversions (`< 13/18`), authentic-`80` non-regression, `4/4` relevant contradiction preservation, and clear separation over matched random-backbone readouts.
- **Keep `S02-C`, backbone training, fresh qualification, and Phoenix integration on HOLD.**
