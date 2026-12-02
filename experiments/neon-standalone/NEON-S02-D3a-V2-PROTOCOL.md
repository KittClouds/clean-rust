# NEON-S02-D3a-v2 Protocol — Coordinated Relational Readout & Conditional `D3b` Transfer

- **Stage:** `NEON-S02-D3a-v2` (2x2 Coordination Ablation + Separate Modality-Data Ablation + Length-Shift Audit + Conditional `D3b`)
- **Date:** `2026-11-24`
- **Authorization Basis:** Owner Directive `NEON-S02-D3a-v2 · Coordinated Relational Readout` (`2026-11-24`)
- **Immutable Parent Binding:** `NEON-S02-D3-CLOSEOUT-MANIFEST.json` (`SHA-256: 26f4cfe79c492103d0458352180431371cdfe25e408f35ccbc6d0fbda6fdbed4`)
- **Custody & Isolation Invariants:**
  - All `S00`–`S02-D3` artifacts, `v1` checkpoints, commitments, and `W9–W10 / T_test` preserved byte-identical
  - `PHOENIX_DIFF_COUNT == 0`; zero access to BEIR `validation`, retired `HELD_OUT`, `WITNESS`/`ff-wtns-*`, or `swords`/`coinco` `test`
  - Zero training or model selection on `W9–W10`, `W11–W12`, or Neon DEV (`40` queries / `150` docs)
  - Immutable frozen `LFM3-1.7B-Base` weights (`SHA-256: 61a3f541d65b03a2180d08964bf0d55e349463a2706032814d455ae046bc8b59`) verified before and after execution; `config.json` verified: `L14 = full_attention` (`hidden_states[15]`), `L15 = conv` (`hidden_states[16]`), `max_position_embeddings = 262,144`
  - No UltraBERT rescue campaign and no additional token-interaction summary-statistics branch

---

## 1. Fresh Independent Transfer Instrument (`W11–W12 / T_test_v2`) & Length-Shift Suite

- **`W9–W10 / T_test` Retired as Unseen Gate:** Treated strictly as opened diagnostic material.
- **New Unseen Qualification Gate (`d3_teaching_data/s02d3a_v2_W11_W12_test_v2.json`):**
  - `396` `body_only` items across two completely new synthetic operational domains (`W11_WaterTreatment`, `W12_SubseaTelecom`) and a completely new surface template family (`T_test_v2`), balanced across all `10` transformation families (`F01`–`F10`), with exact `36` counterfactual groups (`18 F01 + 12 F02 + 6 F09`) and `24` `F10` unresolved open-direction assertions.
  - Leakage audit (`results/s02d3a_v2_leakage_audit.json`): `0` exact/5-gram hits vs Neon and `W1–W10`, `0` Neon terms, max token Jaccard vs Neon `0.2083` (queries) / `0.1515` (docs), strict world & template disjointness `True`.
- **Registered Complete Inference Context Limit:** **`MAX_SEQ_LEN = 1024`** (`max_q = 128`, `max_d = 1024 - prefix - q`).
- **Independent Non-Neon `384 -> 1024` Length-Shift Audit (`d3_teaching_data/s02d3a_v2_length_shift_non_neon.json`):**
  - `120` independent long-document items constructed from `W11–W12` (`12`/family, decisive clause placed after ~480 tokens of operational shift preamble, total length ~`580–650` tokens).
  - Audited at both `max_len = 384` (decisive clause truncated) and `max_len = 1024` (`0` truncations, exact `q_span`/`d_span` verified) before any authorized `D3b` evaluation.

---

## 2. 2x2 Factorial Coordination Design (Matched Across `CPU-Combined`, `LFM3-Frozen`, `LFM3-Random`)

Within each substrate (`CPU-Combined` `48d`, `LFM3-Frozen` `8192d`, `LFM3-Random` `8192d`), architecture depth, trunk width (`128`), stage-2 width (`64`), coarse domain-agnostic operation-group indicator (`5`-dim one-hot), `3` committed seeds (`{101, 202, 303}`), `40` epochs, `AdamW(lr=1e-3, wd=1e-2)`, cosine LR, and multi-task cross-entropy loss are **strictly matched**:

| Arm | Learned Axis Coupling | Operation-Aware Logical Consistency | Stage-2 Input (`z_compat`, `z_suff`) |
| :--- | :--- | :--- | :--- |
| **`V1-Hist`** | Historical `v1` frozen ckpt | No | Unchanged `v1` checkpoint (historical control on `W11–W12`) |
| **`V2-A`** | **No** (parallel) | **No** | `[h(128), op_group(5)]` (`133d`) |
| **`V2-B`** | **No** (parallel) | **Yes** | Exact `V2-A` weights + operation-aware consistency rule |
| **`V2-C`** | **Yes** (two-stage) | **No** | `[h(128), softmax(axis_logits)(12), op_group(5)]` (`145d`, `+768` params) |
| **`V2-D`** | **Yes** (two-stage) | **Yes** | Exact `V2-C` weights + operation-aware consistency rule |

### Separate Unconfounded Teaching-Data Ablation
- **`Data-Base` (Primary):** Exact unchanged `v1` `W1–W6` training split (`1,188` items) and unchanged `W7–W8` `dev_select` (`396` items).
- **`Data-ModBal` (Secondary, Independently Evaluated):** `W1–W6` `1,188` items + `144` separately stored balanced `F04` deontic modality items strictly within `W1–W6` (`s02d3a_v2_train_mod_addon.json`, total `1,332` train items; unchanged `W7–W8` `dev_select`). Evaluated across all `V2-A..V2-D` cells independently so architectural effects and data effects are never confounded.

### Operation-Aware Logical Consistency Rule (Used Identically in `V2-B` & `V2-D`)
1. **Unresolved Preservation First:** If `max(p_compat["unresolved"], p_suff["unresolved"]) >= 0.45`, preserve `unresolved` unchanged (never coerce unresolved assertions into `incompatible`).
2. **Neutral-Unrelated Preservation:** If `argmax(p_compat) == neutral_unrelated` and `p_compat["neutral_unrelated"] >= 0.50`, preserve `neutral_unrelated`.
3. **Operation-Aware Axis Entailment (ONLY when neither unresolved nor neutral-unrelated):**
   - `relation_direction` + `p_role[reversed] >= 0.50` → shift `compatible` mass to `incompatible` (and `sufficient/partial` to `insufficient`).
   - `{contract_requirement, status_distinction, safety_invariant, policy_prohibition, failure_identification}` + `p_mod[mismatch] >= 0.50` → shift `compatible` to `incompatible`.
   - `{spec_lookup, incident_diagnosis, identifier_lookup, flag_lookup, config_lookup, version_lookup}` + `p_scope[mismatch] >= 0.50` → shift `compatible` to `incompatible`.
   - Operation-aware polarity (never unconditional contradiction veto!):
     - `{failure_identification, refutation_lookup, policy_prohibition, defect_identification}`: `negated_or_contradicted` is NEVER vetoed; only `p_pol[affirmed] >= 0.65` with `p_mod[match] < 0.50` shifts `compatible` to `incompatible`.
     - `success_identification`: `p_pol[negated_or_contradicted] >= 0.65` shifts `compatible` to `incompatible`.
     - All other operations: NO polarity veto.

---

## 3. Unchanged Sealed `G1–G4` Gate & Conditional `D3b` Selection Rule

Evaluated strictly on fresh unseen **`W11–W12 / T_test_v2`** (`396` items, `36` counterfactual groups, `24` `F10` unresolved items):
- **`G1`:** `z_compatibility` accuracy `>= 75.0%` (`>= 297/396`) AND 6-head macro-F1 `>= 70.0%`
- **`G2`:** Complete counterfactual-group consistency `>= 70.0%` (`>= 26/36` across `18 F01 + 12 F02 + 6 F09`)
- **`G3`:** `F10` open-direction unresolved abstention `F1 >= 75.0%`
- **`G4` (neural arms):** `>= +15.0 pp` `z_compatibility` accuracy advantage over matched `LFM3-Random` cell

### Independently Committed Candidate Selection Rule for `D3b`
1. Only arms passing **ALL `G1–G4`** on `W11–W12 / T_test_v2` are eligible.
2. Among eligible `LFM3-Frozen` arms (and separately among eligible `CPU-Combined` arms), select the single winning candidate strictly by **highest `dev_select` (`W7–W8`) 6-head macro-F1** (tie-break: `dev_select` counterfactual consistency, then prefer `Data-Base` if within `0.50 pp`). Never select on `W11–W12` or Neon.
3. Verify `MAX_SEQ_LEN = 1024` truncation audit on the non-Neon length-shift suite (0 truncations at 1024 and positive recovery vs 384) before launching `D3b`.
4. If at least one eligible arm unlocks `D3b`, execute **ONE frozen `body_only` pass** over the unchanged `543`-pair `F01_MultiEnt_B20` Neon DEV inventory (`beta = 0.50` primary, `beta = 0.25` logged sensitivity, `title_plus_body` leakage diagnostic only), evaluating the selected arm(s) alongside their matched `V2` `CPU-Combined` and `LFM3-Random` controls, `B3` (`78.3574%`), `B5` (`77.9612%`), `D2_DetRel_PureCues` (`79.87%`), and `D2_DetRel_Blend_Over_B5` (`78.25%`), preserving all `AMD-08..AMD-13` metrics, `83/15` resolvable/underdetermined accounting, `>= 83.1613%` target, authentic-80 non-regression, `4/4` contradiction preservation, `0` identity violations, and full inference economics.
5. If **no** arm passes all `G1–G4` on `W11–W12 / T_test_v2`, **HOLD `D3b` again** and close out `D3a-v2` negatively with zero Neon evaluation spent.
