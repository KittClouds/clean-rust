# NEON-S02-D3 Closeout Report — Pre-Training Gates (`AMD-07` / `AMD-10`) & Isolated Factorized Readout Acquisition (`D3a`)

- **Stage:** `NEON-S02-D3` (`D3-Prep` + `D3a` Independent Operator Acquisition; `D3b` **HELD BY SEALED PRE-TRAINING GATE**)
- **Date:** `2026-11-24`
- **Parent Binding Manifest:** [NEON-S02-D-CLOSEOUT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-D-CLOSEOUT-MANIFEST.json) (`SHA-256: c0e4052647002a71b6eac169cf883d34b5dde1a4745767929f5358ae8c7aabd9`)
- **Pre-Training Commitment Manifest:** [NEON-S02-D3-COMMITMENT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-D3-COMMITMENT-MANIFEST.json) (`SHA-256: 44bad81a3cb0a8b4922f2a65b91cdc6aad86f82763ab2068b887e03954668c88`)
- **Frozen `D3a` Readout Manifest:** [NEON-S02-D3a-FROZEN-READOUT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-D3a-FROZEN-READOUT-MANIFEST.json)
- **Disposition:**
  `NEON_S02_D3_PREP_AND_D3A_COMPLETE / AMD07_12_OF_13_OPEN_DIR_ROLE_REVERSAL_CONFIRMED / AMD10_BODY_ONLY_ORACLE_GATE_PASSED_AT_BETA050 / D3A_REPRESENTATION_ACCESSIBILITY_CONFIRMED_LFM3_PLUS_50_8PP_OVER_RANDOM / D3A_INTERNAL_COUNTERFACTUAL_GATE_G2_NOT_MET / D3B_FROZEN_NEON_TRANSFER_HELD_ZERO_NEON_EVALUATION_SPENT / S02_C_HOLD / FRESH_QUALIFICATION_HOLD / PHOENIX_INDEPENDENT`

---

## 1. Executive Summary

`NEON-S02-D3` executed its mandatory pre-training audits (`AMD-07`, `AMD-10`), constructed a strictly isolated, zero-leakage `10`-world / `10`-family teaching corpus (`1,980` `body_only` pairs), sealed its protocol and code prior to training, and executed `D3a` operator acquisition across a matched `9`-arm ladder (`3` learned CPU controls, `2` matched random-backbone controls, `4` frozen neural-backbone arms across `UltraBERT-150M` and `LFM3-1.7B-Base`) with **zero contact with Neon DEV**.

**Key scientific outcomes:**

1. **`AMD-07` Exact Cross-Tabulation Confirmed Scientist 2's Hypothesis (`12/13`):** Direct pair-by-pair cross-tabulation of all `98` committed fixed pairs `P_q` proves that **`12` of `B3`'s `13`** (and `12` of `B5`'s `13`) `role_reversal` inversions belong to the single-pair `body_only`-underdetermined open factual-direction subset (`Q16: 4`, `Q18: 6`, `Q20: 2`). The **sole `body_only`-resolvable `role_reversal` inversion** in both `B3` and `B5` is `Q17 (DOC-095 vs DOC-116)`. Across all `98` pairs, `83` are `body_only`-resolvable (`28` `B3` inv, `31` `B5` inv) and `15` are open-direction underdetermined (`12` `B3`/`B5` inv).
2. **`AMD-10` Visibility-Aware `body_only` Oracle Gate Passed — With a Critical Scale Discovery:** Enforcing strict `unresolved` abstention (baseline order preservation) on open factual-direction pairs, the visibility-aware `body_only` typed compatibility oracle **supports the retained `>= 83.1613%` target** under both Hard 3-Tier (`86.12%` / `87.03%` over `B3`; `87.12%` / `88.40%` over `B5`) and bounded additive intervention **`beta = 0.50`** (`86.08%` / `85.18%` over `B3`; `87.95%` / `87.51%` over `B5`). Conversely, distractor-demotion-only (`80.60%` over `B3`) and weak `S02-D2` blend scales `beta = 0.25/0.35` (`82.50% / 83.09%` over `B3`) **cannot mathematically reach `83.1613%` even for a 100%-accurate oracle**.
3. **Frozen Neural Representation Accessibility Confirmed (`D3a`, Unseen Worlds `W9–W10` & Unseen Templates `T_test`):** Unlike `S02-D1`'s failed zero-shot interfaces (`23.47%` / `35.71%`), small factorized readouts (`small_mlp`, `h=128`, `0.06%` of backbone params) trained strictly on disjoint synthetic worlds unlocked strong zero-shot unseen-world relational transfer:
   - **`D3-LFM3-Frozen` (`0.5*(L14_full_attention + L15_conv)`):** **`89.14%`** `z_compatibility` accuracy (**`+50.76 pp`** over matched `D3-LFM3-Random = 38.38%`), **`87.82%`** 6-head macro-F1, **`97.47%`** `z_role`, **`100.0%`** `z_scope`, **`94.70%`** `z_modality`, **`100.0%`** `F10` open-direction unresolved abstention F1, **`100.0%`** on `F03/F06/F07/F08`, and **`83.33%`** on `F02`.
   - **`D3-CPU-Combined` (`48`-dim domain-agnostic lexical+relational features):** **`87.63%`** `z_compatibility` accuracy, **`85.22%`** 6-head macro-F1, **`100.0%`** `F10` abstention F1, **`100.0%`** on `F01` active/passive, but collapsed to **`50.0%` (`0/12` groups)** on `F02` and **`58.33%`** on `F07` (where `D3-LFM3-Frozen` achieved `83.33%` and `100.0%`).
   - **`D3-UB-Frozen` (`UltraBERT-150M`):** **`77.27%`** `z_compatibility` (**`+25.50 pp`** over `D3-UB-Random = 51.77%`), confirming `S02-D1`'s `[CLS]` collapse was an interface failure, but trailing `D3-LFM3-Frozen` by `-11.87 pp` (`-33.3 pp` on counterfactual consistency).
4. **Sealed Pre-Training `D3a` Gate (`G2`) Enforced — `D3b` HELD (Zero Neon Evaluation Spent):**
   - Although `D3-LFM3-Frozen` and `D3-CPU-Combined` passed `G1` (`compat >= 75%`, `6-head F1 >= 70%`), `G3` (`F10` abstention `F1 >= 75%`), and `G4` (`>= +15 pp` over random backbone), **`0 / 9` arms passed the precommitted `G2` counterfactual consistency gate (`>= 70.0%` across full `F01`, `F02`, `F09` groups)** (`D3-CPU-Combined = 55.56%`, `D3-LFM3-Frozen = 50.00%`, `D3-UB-TokenInteraction = 25.00%`, `D3-UB-Frozen = 16.67%`).
   - **Actionable Root-Cause Diagnosis (`results/s02d3a_counterfactual_diagnosis.json`):** On `D3-LFM3-Frozen`, the parallel uncoupled `z_compatibility` head contradicted its **own** `z_role` head on **`15` `F01` reversed examples** where `z_role` had already decoded `reversed` (`z_role` accuracy on `F01` was `94.44%`!). Applying a read-only diagnostic axis-veto rule (`p_role=reversed / p_modality=mismatch / p_scope=mismatch >= 0.50 -> incompatible`) lifts `D3-LFM3-Frozen` counterfactual consistency from `50.00%` (`18/36`) to **`69.44%` (`25/36`: `14/18` `F01`, `7/12` `F02`, `4/6` `F09`)** with zero retraining.
   - **Strict Governance Compliance:** Per the sealed pre-training commitment (`run_s02d3b_neon_transfer.py` assertion `unlock_d3b_frozen_neon_transfer == True`) and Owner Directive ("`D3b` — Conditional on `D3a` Passing"), we **did NOT relax `G2`, did NOT retrain, and did NOT touch Neon DEV**. The single frozen `D3b` Neon evaluation remains **100% unspent**.

---

## 2. Parent Integrity & Custody Receipt

Artifact: [s02d3_frozen_parent_receipt.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3_frozen_parent_receipt.json)

- Exact parent binding verified: `NEON-S02-D-CLOSEOUT-MANIFEST.json` `SHA-256 = c0e4052647002a71b6eac169cf883d34b5dde1a4745767929f5358ae8c7aabd9` (`match = True`).
- All ancestor manifests (`S00`, `S01`, `S02A`, `S02A_F01`, `S02B`, `S02D`): `0` hash mismatches (`all_parent_hashes_intact = True`).
- `PHOENIX_DIFF_COUNT = 0` (`git diff --name-only HEAD -- phoenix-native`).
- Immutable frozen backbone weights verified byte-identical before and after `D3a` extraction:
  - `UltraBERT-150M` (`model.safetensors`): `cade6bc9f5a0e7430a323fa2a0065a7d851b1751fa55b3df5a56212b6e084f44`
  - `LFM3-1.7B-Base` (`model.safetensors`): `61a3f541d65b03a2180d08964bf0d55e349463a2706032814d455ae046bc8b59`
- Standalone Rust test suite (`cargo test --offline`): **`42/42` passing**.

---

## 3. `AMD-07` Read-Only Cross-Tabulation of All `98` Fixed Pairs `P_q`

Artifact: [s02d3_amd07_pq_crosstab.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3_amd07_pq_crosstab.json)

| Relationship Family | Total `P_q` | `body_only` Resolvable | Open-Dir Underdet | `B3` Inv (Res / Und) | `B5` Inv (Res / Und) | `D2_PureCues_B3` Inv (Res) | `D2_Blend_B5` Inv | `Oracle_A2_BodyOnly` Residual |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `role_reversal` | 18 | 3 | 15 | **13** (**1** / **12**) | **13** (**1** / **12**) | 13 (1) | 13 | 12 |
| `contradiction` | 14 | 14 | 0 | 6 (6 / 0) | 6 (6 / 0) | 5 (5) | 5 | 0 |
| `modality_difference` | 12 | 12 | 0 | 8 (8 / 0) | 8 (8 / 0) | 7 (7) | 8 | 0 |
| `scope_difference` | 54 | 54 | 0 | 13 (13 / 0) | 16 (16 / 0) | 10 (10) | 14 | 0 |
| **ALL `98` PAIRS** | **98** | **83** | **15** | **40** (**28** / **12**) | **43** (**31** / **12**) | **35** (**23**) | **40** | **12** |

- **Direct verification of Scientist 2's hypothesis:** **`CONFIRMED = True`**. Exact breakdown of `B3`'s `13` `role_reversal` inversions: `Q16 = 4`, `Q18 = 6`, `Q20 = 2` (`12` open-direction underdetermined), plus **`Q17 (DOC-095 vs DOC-116) = 1`** (sole `body_only`-resolvable `role_reversal` inversion, where `Q17` explicitly states the premise `"Given Node Alpha is immediately inside Node Beta"`). `Q19/DOC-120` is also an open factual-direction pair (`1` pair, `0` inversions in `B3`/`B5`), yielding `15` total open-direction pairs and `83` `body_only`-resolvable pairs.

---

## 4. `AMD-10` Visibility-Aware, Body-Only Typed Compatibility Oracle Gate

Artifact: [s02d3_visibility_aware_oracle.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3_visibility_aware_oracle.json)

- **Label Provenance:** Uses binary relevance (`grade > 0`) for `body_only`-resolvable `compatible` states (never grade magnitudes `3 vs 2 vs 1`), semantic distractor tags for `body_only`-resolvable `incompatible` states, and explicitly forces `unresolved` abstention (preserving exact baseline `B3`/`B5` order) on open factual-direction candidates (`PrimaryPairUnresolved`: `8` opposing assertion candidates on `Q16/18/19/20`, yielding `123 compatible`, `29 incompatible`, `383 unrelated`, `8 unresolved`; `UltraStrictWholeOpenDirQueryAbstain`: all `58` candidates on `Q16/18/19/20` marked `unresolved`).

| Oracle Formulation (Visibility-Aware `body_only`) | Over `B3` (`78.36%`) | Margin vs `83.16%` | `B3` Auth80 (`C / Sub`) | Over `B5` (`77.96%`) | Margin vs `83.16%` | `B5` Auth80 (`C / Sub`) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `Oracle_VisB_Hard3Tier_PrimaryPairUnresolved` | **86.12%** | **+2.95 pp (PASS)** | `53.92% / 68.92%` | **87.12%** | **+3.96 pp (PASS)** | `52.45% / 69.03%` |
| `Oracle_VisB_Hard3Tier_UltraStrictWholeOpenDir` | **87.03%** | **+3.87 pp (PASS)** | `47.21% / 65.74%` | **88.40%** | **+5.24 pp (PASS)** | `47.68% / 66.88%` |
| `Oracle_VisB_BoundedAdditive_beta025_Primary` | 82.50% | -0.66 pp (FAIL) | `44.14% / 60.62%` | 82.30% | -0.87 pp (FAIL) | `46.30% / 65.81%` |
| `Oracle_VisB_BoundedAdditive_beta035_Primary` | 83.09% | -0.07 pp (FAIL) | `45.23% / 61.08%` | **87.42%** | **+4.26 pp (PASS)** | `47.84% / 67.96%` |
| **`Oracle_VisB_BoundedAdditive_beta050_Primary`** | **86.08%** | **+2.92 pp (PASS)** | `50.48% / 67.31%` | **87.95%** | **+4.79 pp (PASS)** | `49.03% / 67.99%` |
| **`Oracle_VisB_BoundedAdditive_beta050_UltraStrict`** | **85.18%** | **+2.02 pp (PASS)** | `46.01% / 64.13%` | **87.51%** | **+4.35 pp (PASS)** | `47.20% / 65.83%` |
| `Oracle_VisB_DemoteIncompatOnly_Primary` | 80.60% | -2.56 pp (FAIL) | `37.10% / 55.43%` | **83.87%** | **+0.71 pp (PASS)** | `39.42% / 59.38%` |
| `Oracle_VisB_CompatSufficiencyOnly_Primary` | **86.12%** | **+2.95 pp (PASS)** | `53.92% / 68.92%` | **87.12%** | **+3.96 pp (PASS)** | `52.45% / 69.03%` |

**`AMD-10` Conclusion:** The retained `83.1613%` target **IS** mathematically supported under the factorized compatibility + sufficiency operator with committed bounded additive scale **`beta = 0.50`**, whereas distractor-demotion-only (`80.60%`) and `beta = 0.25/0.35` over `B3` cannot mathematically reach `83.1613%`.

---

## 5. Isolated Teaching Corpus & Leakage Audit

Artifacts: [build_s02d3_teaching_corpus.py](file:///c:/code%20land/clean-rust/experiments/neon-standalone/scripts/build_s02d3_teaching_corpus.py), [s02d3_teaching_leakage_audit.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3_teaching_leakage_audit.json)

- **`1,980` `body_only` items** across `10` completely disjoint synthetic operational worlds (`train`: `1,188` across `W1_Avionics..W6_CompilerPass` with template family `T_train`; `dev_select`: `396` across `W7_ClearingHouse, W8_Greenhouse` with `T_dev`; `internal_transfer_test`: `396` across `W9_RailSignaling, W10_SatGround` with `T_test`), covering all `10` required transformation families (`F01`–`F10`).
- **Leakage audit against all `40` Neon queries and `150` Neon docs:** `0` exact duplicates, `0` shared 5-grams (queries and docs), `0` Neon/Phoenix/Frizz/Bonsai/Witness/UltraBERT/LFM3 entity terms, max token Jaccard `0.2778` (queries) and `0.2069` (docs), `strict_world_and_template_disjointness = True`, **`leakage_audit_passed = True`**.

---

## 6. `D3a` Independent Operator Acquisition Results (Unseen `W9–W10 / T_test`, Zero Neon Contact)

Artifacts: [s02d3a_acquisition_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3a_acquisition_results.json), [s02d3a_counterfactual_diagnosis.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3a_counterfactual_diagnosis.json)

### 6.1 Matched 9-Arm Ladder (`3` Seeds `{101, 202, 303}`, Linear-First with `dev_select`-Only MLP Escalation)

| Arm ID | Dim | Selected Arch (`linDv -> mlpDv`) | `6-Head F1` (Ens / Seed ± SD) | `z_compat` Acc (Ens / Seed ± SD) | `dRand` (`z_compat`) | `F10` Unres F1 | Raw `G2` CF (`36` grps) | Diag Axis-Veto CF | `D3a` Gate |
| :--- | ---: | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| `D3-CPU-LexPos` | 20 | `small_mlp` (`60.1 -> 68.5`) | `67.5%` (`68.5 ± 0.6`) | `68.4%` (`70.3 ± 1.5`) | n/a | 100.0% | 5.6% (2/36) | 5.6% (2/36) | FAIL (`G1,G2`) |
| `D3-CPU-DetRel` | 28 | `linear` (`81.2 -> 82.9`) | `76.1%` (`76.1 ± 0.4`) | `84.3%` (`84.3 ± 1.3`) | n/a | 80.0% | 50.0% (18/36) | 50.0% (18/36) | FAIL (`G2`) |
| `D3-CPU-Combined` | 48 | `small_mlp` (`83.9 -> 89.7`) | `85.2%` (`85.6 ± 1.0`) | `87.6%` (`87.0 ± 2.8`) | n/a | 100.0% | **55.6%** (20/36) | 55.6% (20/36) | FAIL (`G2`) |
| `D3-UB-Random` | 3,072 | `linear` (`39.0 -> 39.2`) | `46.6%` (`45.7 ± 0.8`) | `51.8%` (`49.0 ± 2.0`) | base | 47.3% | 0.0% (0/36) | 0.0% (0/36) | Control |
| `D3-UB-Frozen` | 3,072 | `small_mlp` (`61.3 -> 69.6`) | `79.6%` (`78.5 ± 1.9`) | `77.3%` (`77.1 ± 0.9`) | **+25.5 pp** | 70.3% | 16.7% (6/36) | 30.6% (11/36) | FAIL (`G2,G3`) |
| `D3-UB-TokenInteraction` | 3,096 | `small_mlp` (`61.4 -> 71.4`) | `80.2%` (`78.7 ± 1.4`) | `77.3%` (`77.7 ± 1.0`) | **+25.5 pp** | 76.9% | 25.0% (9/36) | 27.8% (10/36) | FAIL (`G2`) |
| `D3-LFM3-Random` | 8,192 | `linear` (`34.8 -> 35.8`) | `34.6%` (`33.8 ± 0.4`) | `38.4%` (`37.8 ± 1.0`) | base | 33.1% | 0.0% (0/36) | 0.0% (0/36) | Control |
| **`D3-LFM3-Frozen`** | 8,192 | `small_mlp` (`76.3 -> 89.5`) | **`87.8%`** (`88.1 ± 0.9`) | **`89.1%`** (`89.2 ± 2.0`) | **+50.8 pp** | **100.0%** | 50.0% (18/36) | **69.4%** (25/36) | FAIL (`G2`) |
| `D3-LFM3-TokenInteraction` | 8,216 | `small_mlp` (`75.5 -> 88.7`) | `87.0%` (`86.7 ± 0.4`) | `87.6%` (`87.4 ± 0.9`) | **+49.2 pp** | 100.0% | 44.4% (16/36) | 58.3% (21/36) | FAIL (`G2`) |

### 6.2 Per-Head & Per-Family Breakdown (Unseen `W9–W10 / T_test`)

| Arm | `z_role` Acc | `z_pol` Acc | `z_mod` Acc | `z_scope` Acc | `F01` Act/Pas | `F02` Subj/Obj | `F03` Pol | `F04` Mod | `F05` Epi | `F06` Scope | `F07` WrongOp | `F08` Suff | `F09` SameDoc | `F10` Unres |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `D3-CPU-Combined` | 96.97% | 88.38% | 90.40% | 90.15% | **100.0%** | 50.0% | 100.0% | 66.7% | 91.7% | 91.7% | 58.3% | 100.0% | 83.3% | 100.0% |
| `D3-UB-Frozen` | 92.17% | 85.61% | 91.41% | 94.19% | 73.6% | 50.0% | 75.0% | 63.9% | 72.2% | 88.9% | 100.0% | 100.0% | 62.5% | 69.4% |
| **`D3-LFM3-Frozen`** | **97.47%** | **88.64%** | **94.70%** | **100.0%** | 73.6% (`94.4%` `z_role`!) | **83.3%** | **100.0%** | 63.9% | 86.1% | **100.0%** | **100.0%** | **100.0%** | **91.7%** | **100.0%** |

### 6.3 Compute, Memory, and Parameter Footprint (`D3a`)

- Total `D3a` wall time: `365.9 s` (all 4 backbone extractions + 9 arms × 2 architectures × 3 seeds); fixed Windows RSS: `480.8 MiB` start → `2,251.7 MiB` end (`5,232.8 MiB` peak RSS).
- **CPU (`D3-CPU-Combined`):** `1.433 s` total extraction across all `1,980` items (`0.72 ms/item` CPU), `9,108` params/seed (`116.3 KB` 3-seed checkpoint), `9.26 s` 3-seed training, `0 MiB` GPU VRAM.
- **Frozen `UltraBERT-150M` (`D3-UB-Frozen`):** `11.48 s` train extraction (`9.67 ms/item` GPU at `bs=32`), `684.1 MiB` peak GPU VRAM, `396,180` readout params/seed (`4.80 MB` 3-seed checkpoint), `10.00 s` 3-seed training.
- **Frozen `LFM3-1.7B-Base` (`D3-LFM3-Frozen`):** `19.55 s` train extraction (`16.46 ms/item` GPU at `bs=16`, `14.29 ms/item` on `internal_transfer_test`), `3,723.8 MiB` peak GPU VRAM (`3,950 MiB` reserved), `1,051,540` readout params/seed (`0.06%` of `1.7B`; `12.72 MB` 3-seed checkpoint), `9.46 s` 3-seed training.
- Full `D3b` Neon end-to-end latency economics (`AMD-13`) were not executed because `D3b` was held by the sealed `D3a` gate.

---

## 7. Scientific Diagnosis & Narrow Proposal for Owner Review

`NEON-S02-D3a` answered the core Frozen Fabrique representation-accessibility question cleanly **without spending Neon DEV**:

1. **Frozen `LFM3-1.7B-Base` (`L14_full_attention + L15_conv`) genuinely encodes transferable relational operations** (`+50.8 pp` over matched random init, `97.5%` `z_role`, `100%` `z_scope`, `94.7%` `z_modality`, `100%` `F07`, `83.3%` `F02`, `100%` `F10` abstention on completely unseen worlds and unseen templates).
2. **Frozen `UltraBERT-150M` is measurably weaker** (`77.3%` vs `89.1%`, `16.7%` CF vs `50.0%` raw / `69.4%` axis-veto) and is outperformed on unseen worlds by a `48`-dim learned CPU baseline (`D3-CPU-Combined = 87.6%`).
3. **Why `G2` failed (`50.0% < 70.0%`):** Parallel independent linear heads allowed `z_compatibility` to ignore its own `z_role` (`94.4%` on `F01`), `z_modality`, and `z_scope` predictions (`15` explicit `z_role=reversed` vs `z_compat=compatible` contradictions on `F01`). Simply enforcing axis-violation consistency lifted `D3-LFM3-Frozen` from `50.0%` to `69.4%` (`25/36`) with zero retraining.
4. **Proposed Next Step (Subject to Owner Authorization — NOT Executed Here):**
   - Authorize a narrow **`NEON-S02-D3a-v2`** iteration strictly on the isolated teaching corpus (zero Neon contact until `G1–G4` pass) testing a **2-stage factorized readout** where `z_compatibility` and `z_sufficiency` explicitly condition on the predicted axis logits `[h_hidden, z_role, z_polarity, z_modality, z_scope]` (plus logical axis-violation coupling in `F(Z, o(q))` and balanced `F04` deontic modality contrast), retaining `D3-CPU-Combined` and `D3-LFM3-Random` as matched controls.
   - Only if `D3a-v2` passes all four precommitted gates (`G1–G4`, including `G2 >= 70.0%`) on unseen `W9–W10 / T_test`, unlock the single unspent frozen `D3b` `body_only` transfer pass over Neon DEV.

Stopped cleanly at `NEON-S02-D3` closeout. Zero Neon `D3b` evaluation spent, zero retraining, zero `S02-C`, zero fresh qualification, and zero Phoenix modification.
