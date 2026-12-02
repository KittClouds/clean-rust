# NEON-STANDALONE · S02-D2 Conditional Inference-Only Ranking Intervention Protocol

**Stage:** `NEON-S02-D2` (Conditionally Unlocked by `OBS_DetRelRules` Passing the `S02-D1` Gate; Frozen Neural Zero-Shot Observers Recorded as Failed `S02-D1` Gate & Included Strictly as End-to-End Negative/Random Controls)  
**Frozen Environment:** Identical `F01_MultiEnt_B20` `543`-pair candidate inventory, exact unchanged `B3_RRF_3Way` (`78.3574%`) and `B5_DetLexStruct` (`77.9612%`) references, exact fixed `98`-pair semantic inversion inventory `P_q`. Zero candidate membership changes, zero admission changes, zero eligibility promotions, zero training, zero label usage at inference.

---

## 1. `S02-D1` Gate Disposition
- **`OBS_DetRelRules` (CPU deterministic relational comparator):** **PASSED** (`66.33%` on `P_q`, `64.29%` `body_only`, `70.24%` / `69.05%` `body_only_resolvable`, vs `B3` `59.18%`, `B5` `56.12%`, `OBS_TokenPosFeatures` `56.12%` / `53.06%`).
- **`OBS_UltraBERT_ZeroShot_MLM`:** **FAILED `S02-D1` GATE** (`23.47%` vs `RandomInit` `46.94%`; `[CLS]` cosine distance `0.000363` vs random `0.654995`).
- **`OBS_LFM3_ZeroShot_LLR`:** **FAILED `S02-D1` GATE** (`35.71%` vs `RandomInit` `40.82%`; `50.0%` `DocFirst` flip rate; `100.0%` pairwise `A/B` position flip rate; order-debiased pairwise `59.18%` still trails CPU `OBS_DetRelRules` `64.29%`).

---

## 2. Precommitted Developmental Target & Oracle Ceilings (`AMD-03`)
- **Primary Reference (`B3_RRF_3Way`):** `78.3574%` (`H_R` to `Oracle_C` = `14.4118 pp`).
- **Competing Deterministic Reference (`B5_DetLexStruct`):** `77.9612%`.
- **Proposed Developmental Target (full typed compatibility, supported by `Oracle_B = 88.65%`, `+10.30 pp`):** `>= +4.8039 pp` (`>= 83.1613%`).
- **Pure Semantic-Distractor-Only Repair Oracle Ceiling (`Oracle_A2`):** **`+3.21 pp` (`81.57%`) over `B3`** (`+2.25 pp` body-only resolvable) and **`+6.71 pp` (`84.67%`) over `B5`** — recorded explicitly without lowering the proposed target.

---

## 3. Precommitted Bounded Intervention Arms (Zero Tuning, Fixed `alpha = 0.25`)

All arms operate over the exact `543` frozen candidates; eligibility tier (`hard_identity_eligible` vs `partial_entity_inspectable`) is never upgraded. Deterministic tie-break: descending score, `hard_identity_eligible` before `partial_entity_inspectable`, ascending baseline rank, ascending `doc_idx`.

| Arm ID | Base Ranker | Observer Input | Exact Intervention Formula |
| :--- | :--- | :--- | :--- |
| `B3_RRF_3Way` | `B3` | None (unchanged) | Frozen `B3` |
| `B5_DetLexStruct` | `B5` | None (unchanged) | Frozen `B5` |
| `D2_DetRel_Blend_Over_B3` | `B3` | `OBS_DetRelRules` (`title+body`) | $0.75\,\tilde{b}_{B3}(q,d) + 0.25\,\tilde{z}_{\text{DetRel}}(q,d)$ |
| `D2_DetRel_BodyOnly_Over_B3` | `B3` | `OBS_DetRelRules` (`body_only`) | $0.75\,\tilde{b}_{B3}(q,d) + 0.25\,\tilde{z}_{\text{DetRel,BO}}(q,d)$ |
| `D2_DetRel_PureCues_Abstain_Over_B3` | `B3` | Pure relational cues (`z_role+z_pol+z_mod+z_scope`, strict abstention when `0`) | $\tilde{b}_{B3}(q,d) + 0.25\,z_{\text{rel\_only}}(q,d)$ |
| `D2_DetRel_Blend_Over_B5` | `B5` | `OBS_DetRelRules` (`title+body`) | $0.75\,\tilde{b}_{B5}(q,d) + 0.25\,\tilde{z}_{\text{DetRel}}(q,d)$ |
| `D2_DetRel_PureCues_Abstain_Over_B5` | `B5` | Pure relational cues (strict abstention when `0`) | $\tilde{b}_{B5}(q,d) + 0.25\,z_{\text{rel\_only}}(q,d)$ |
| `D2_UltraBERT_ZeroShot_Over_B3` *(failed-gate control)* | `B3` | `OBS_UltraBERT_ZeroShot_MLM` | $0.75\,\tilde{b}_{B3}(q,d) + 0.25\,\tilde{z}_{\text{UB}}(q,d)$ |
| `D2_UltraBERT_RandomInit_Over_B3` *(control)* | `B3` | `OBS_UltraBERT_RandomInit_MLM` | $0.75\,\tilde{b}_{B3}(q,d) + 0.25\,\tilde{z}_{\text{UB\_Rand}}(q,d)$ |
| `D2_LFM3_ZeroShot_Over_B3` *(failed-gate control)* | `B3` | `OBS_LFM3_ZeroShot_LLR` | $0.75\,\tilde{b}_{B3}(q,d) + 0.25\,\tilde{z}_{\text{LFM3}}(q,d)$ |
| `D2_LFM3_RandomInit_Over_B3` *(control)* | `B3` | `OBS_LFM3_RandomInit_LLR` | $0.75\,\tilde{b}_{B3}(q,d) + 0.25\,\tilde{z}_{\text{LFM3\_Rand}}(q,d)$ |
| `Oracle_A2`, `Oracle_B`, `Oracle_C` | Analytical | Oracles | Non-executable ceilings |

---

## 4. Mandatory `AMD-01`..`AMD-06` Evaluation Metrics
Report for every arm:
1. Primary normalized realized DCG@10 with direct paired bootstrap 95% CIs vs `B3`, `B5`, and matched random controls.
2. Fixed-pair semantic inversions `I(q)` across the exact `98`-pair `P_q` inventory: full-pool inversions, top-1/top-5/top-10 harmful precedence, corrected inversions, preserved correct preferences, newly introduced inversions, abstention rate.
3. Anti-overfitting split (`AMD-05`): original `11` failure queries vs remaining `29` queries; `grade >= 2` vs `grade == 1`; authentic `80` (BOTH corpus-oracle-normalized contribution AND subset-specific normalized nDCG@10, `AMD-01`!) vs controlled `70`; all `7` strata; preservation of the `4` operation-relevant `contradiction` hits; zero new explicit identity violations & zero eligibility promotions.
4. Measured joint end-to-end latency vs summed component medians (`AMD-06`).
