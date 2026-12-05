# NEON-STANDALONE · S02-D Relational Observation & Semantic Discrimination Protocol

**Stages:**
- **`NEON-S02-D1` (GO):** Semantic failure & visibility audit, targeted analytical oracles, and frozen relational observation ladder across all `543` frozen `(query, doc)` instances.
- **`NEON-S02-D2` (CONDITIONAL GO — gated strictly on `S02-D1` passing an inference-only observer prerequisite):** Bounded, operation-aware ranking intervention over the unchanged frozen `F01_MultiEnt_B20` inventory, evaluated against BOTH `B3_RRF_3Way` and `B5_DetLexStruct`.

**Authorization:** Owner Directive `2026-11-24` + Second-Scientist Review Amendment (`AMD-01`..`AMD-06`):  
`NEON_S02_A_F01_FREEZE_ACCEPTED / NEON_S02_B_ACCEPTED / F01_MultiEnt_B20_FROZEN / B3_RRF_3WAY_PRIMARY_REFERENCE_FROZEN / B5_DETLEXSTRUCT_SECONDARY_REFERENCE_FROZEN / S02_D1_DEV_GO / S02_D2_INFERENCE_ONLY_CONDITIONAL_GO / LEARNED_READOUT_TRAINING_HOLD / BACKBONE_TRAINING_HOLD / S02_C_HOLD / FRESH_QUALIFICATION_HOLD / PHOENIX_INDEPENDENT`

---

## 1. Frozen Parent Environment & Exact Unrounded S02-B Accounting (`AMD-01`)

Verified by [s02d_frozen_parent_integrity_receipt.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d_frozen_parent_integrity_receipt.json) (`all_parent_hashes_intact = true`, `phoenix_diff_count = 0`):
- **Frozen Discovery:** `F01_MultiEnt_B20` (`543` query-document candidate instances across `40` queries; `506` `hard_identity_eligible` + `37` `partial_entity_inspectable`).
- **Dual Mandatory Deterministic Ranking References:**
  - `B3_RRF_3Way` (Primary): **`78.3574%`** (`authentic_80` top-10 contrib = `34.8220%`; inherited `L0` `StrictRevB` audit failures = `170`).
  - `B5_DetLexStruct` (Competing deterministic reference): **`77.9612%`** (`authentic_80` top-10 contrib = `38.3857%`).
- **Dual Headroom Accounting (preserved verbatim without altering S02-B disposition):**
  - Historical S01 realized (`B0_Orig_S01_Realized`): `69.4233%`
  - Expanded-inventory historical ordering (`B0_FixedPool_S01_Tail`): `72.6528%` (`authentic_80` contrib = `37.5572%`)
  - Frozen-pool oracle (`Oracle_C`): `92.7691%`
  - Combined historical gain (`B3 − B0_Orig`): `+8.9341 pp [+2.6340, +16.7474]` (`38.27%` of `23.3458 pp`)
  - Strict fixed-inventory ranking gain (`B3 − B0_FixedPool`): **`+5.7046 pp [+0.4942, +11.5328]`** (`28.36%` of `20.1164 pp`)
  - Strict fixed-inventory ranking gain (`B5 − B0_FixedPool`): **`+5.3085 pp [+1.9226, +9.8564]`**
  - Direct paired `B3 − B5`: `+0.3962 pp [-4.2482, +5.2288]`
  - Remaining fixed-pool headroom above `B3`: **`14.4118 pp`**.

---

## 2. Committed Fixed-Pair Semantic Inversion Inventory `P_q` & Visibility Audit (`AMD-02`, `AMD-03`)

Committed prior to observer execution in [s02d1_inversion_and_visibility_audit.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d1_inversion_and_visibility_audit.json) and [s02d1_targeted_oracles.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d1_targeted_oracles.json):
- **Complete Fixed Pair Inventory (`P_q`):** **`98` relevant-vs-semantic-distractor pairs across `21` queries** (`scope_difference`: `54`, `role_reversal`: `18`, `contradiction`: `14`, `modality_difference`: `12`), keeping exact fixed denominators across all arms:
  - Baseline full-pool inversions `I(q)`: `B3_RRF_3Way = 40 / 98` (`59.18%` pairwise accuracy); `B5_DetLexStruct = 43 / 98` (`56.12%`).
- **Audit of Original `22` S02-B Inversions (`11` Queries):**
  - `15 / 22`: **Self-contained & resolvable from `(query, body_only)` alone** (`Q05`, `Q10`, `Q11`, `Q17`, `Q18/DOC-022`, `Q20/DOC-019,022,018`, `Q24`, `Q27`, `Q32`).
  - `4 / 22` (`Q13` `DOC-027, 023, 057, 050`): **Reclassified from heuristic "missing info" to resolvable topical irrelevance** — visible text cleanly shows those passages do not report decoupled RevC `@10` gain or Iteration 1 `+3` ceiling (`DOC-057` is `TERMINAL_09` fabrique-runtime), whereas visible `DOC-102`/`DOC-018` explicitly do.
  - `3 / 22` (`Q16/DOC-114`, `Q18/DOC-118`, `Q20/DOC-122`): **Genuinely underdetermined from single-pair `body_only`** (open factual-direction questions where the query asks *which* direction holds and the distractor body asserts the opposite direction; fixture titles `"Inverted ..."` leak the label unless controlled!). Matched `title_plus_body` vs `body_only` controls are therefore MANDATORY in `S02-D1`.
- **Targeted Analytical Oracles (`0` constraint cycles; oracle info strictly forbidden in inference):**
  - **Oracle A2 (Complete `P_q` Pairwise Inversion Repair — demoting tagged semantic distractors only):**
    - Over `B3`: **`81.57%` (`+3.21 pp [+0.76, +6.67]`)** (`+2.25 pp` body-only resolvable; by family: `scope = +1.73`, `role = +0.97`, `modality = +0.31`, `contradiction = +0.21`).
    - Over `B5`: **`84.67%` (`+6.71 pp [+2.75, +11.21]`)** (`+5.91 pp` body-only resolvable).
  - **Oracle B (3-Tier Typed Relationship-Compatibility Oracle `F(Z*(q,d), o(q))` — `compatible > neutral/unrelated > incompatible_distractor`, zero use of grade `3/2/1`):**
    - Over `B3`: **`88.65%` (`+10.30 pp [+6.14, +15.00]`)** (leaves `4.12 pp` pure grade ordering to `Oracle_C = 92.77%`).
    - Over `B5`: **`89.66%` (`+11.70 pp [+6.59, +17.09]`)**.
  - **Mechanistic Target Implication (`AMD-03`):**
    - Pure semantic-distractor-only inversion repair over `B3` is **oracle-capped at `+3.21 pp` (`81.57%`)** — below the initial `+4.80 pp` (`83.16%`) proposal.
    - Full typed compatibility observation (`Z(q,d)` including evidence sufficiency/compatibility, `Oracle_B = 88.65%`, `+10.30 pp`) **does** support the `+4.80 pp` (`83.16%`) target. Both ceilings are tracked explicitly without retroactively lowering any committed executable threshold.

---

## 3. Historical Readout Compatibility Audit

Zero historical Frozen Fabrique readouts have a compatible `(query, document)` input/representation contract for open-text retrieval:
- `ff-ub-48`, `ff-lfm3-09`, `ff-s15-*`: finite-language graph-world / `Current`–`Goal` entity-span contracts (strictly incompatible).
- `phoenix-contextual-retrieval-01` (`It1` heads): single-token lexical-substitution contracts (strictly incompatible).
- External NLI/cross-encoder: none present locally offline (`local_files_only=True`).

---

## 4. Precommitted `S02-D1` Frozen Observation Ladder (`AMD-04`, `AMD-05`)

All templates, verbalizers, normalization conventions, and controls are frozen BEFORE execution across ALL `543` candidate instances (`0` prompt tuning on the 11 queries, `0` query-specific rules, `0` neural weight updates):

1. **Interface 1A — `OBS_DetRelRules` (Deterministic CPU Relational Comparator):**
   - Computes fixed operation-aware vector `[z_role, z_polarity, z_modality, z_scope, z_sufficiency]` from general lexical/syntactic cues (directional predicate entity-order check, polarity/failure balance conditioned on `o(q)`, modality status markers, stage/regime token match, IDF content coverage) and scalar compatibility `s_det_rel`.
2. **Interface 1B — `OBS_TokenPosFeatures` (Pure Token/Position Structural Control):**
   - Zero relational keywords, zero pretrained weights: content Jaccard + bigram proximity + entity-pair order agreement + length ratio.
3. **Interface 2A — `OBS_UltraBERT_ZeroShot_MLM` (Pinned Frozen `UltraBERT-150M`, `bfloat16`, `max_tokens=1024`, native MLM head):**
   - `T_UB_Primary` (`title_plus_body`): `"Query: {q} Evidence: {d} Compatible answer: [MASK]."` $\to \log P(\text{yes}) - \log P(\text{no})$
   - `T_UB_BodyOnly`: identical template with document title stripped (decision-surface control!)
   - `T_UB_DocFirst`: `"Evidence: {d} Query: {q} Compatible answer: [MASK]."` (presentation-order control)
   - `T_UB_TrueFalse`: `"Question: {q} | Document: {d} | Accurate match: [MASK]."` $\to \log P(\text{true}) - \log P(\text{false})$ (equivalent verbalizer/delimiter control)
   - Matched random-weight control: `OBS_UltraBERT_RandomInit_MLM` (`seed = 20261124`).
4. **Interface 2B — `OBS_LFM3_ZeroShot_LLR` (Pinned Frozen `LFM3-1.7B-Base`, `bfloat16`, `max_tokens=1024`, native causal LM head):**
   - `T_LFM_Primary` (`title_plus_body`):
     `"Question: {q}\nPassage: {d}\nDoes the passage accurately answer the question without reversing roles, contradicting the claim, or changing scope? Answer (Yes or No):"` $\to \log P(\text{" Yes"}) - \log P(\text{" No"})$
   - `T_LFM_BodyOnly`: identical prompt with document title stripped (decision-surface control!)
   - `T_LFM_DocFirst`: Passage presented before Question (presentation-order control)
   - `T_LFM_AltDelim`: `"Query: {q} | Evidence: {d} | Accurate and compatible answer (True or False):"` $\to \log P(\text{" True"}) - \log P(\text{" False"})$
   - **Pairwise Candidate-Order Reversal Control (`(A, B)` vs `(B, A)`)** across all `98` fixed pairs `P_q` (`title_plus_body` AND `body_only`)!
   - **Per-Axis Typed Zero-Shot Probes (`z_role`, `z_polarity`, `z_modality`, `z_scope`)** on all `543` pairs!
   - Matched random-weight control: `OBS_LFM3_RandomInit_LLR` (`seed = 20261124`).
5. **Interface 3 — Frozen Joint Representation Accessibility Diagnostics (Diagnostic ONLY — NEVER treated as a classifier):**
   - Joint-encoded query-span vs doc-span hidden-state cosine (`joint_qd_cos`) on `UltraBERT-150M` (`Frozen` vs `RandomInit`) and `LFM3-1.7B-Base` `L14`/`L15` (`Frozen` vs `RandomInit`), PLUS perturbation sensitivity (cosine distance between joint representations of `(q, r)` and `(q, d)` on matched role/polarity/modality contrast pairs).

---

## 5. `S02-D1` $\to$ `S02-D2` Conditional Gate Criteria

An inference-only observer qualifies for `NEON-S02-D2` ONLY if on the complete `98`-pair fixed inventory `P_q` (and on the `body_only` decision-surface control):
1. Pairwise relational accuracy exceeds matched random-weight control (for neural observers) and exceeds `55%` on `body_only` without collapsing under presentation-order reversal, AND
2. No training or label feedback is used.

If one or more inference-only observers qualify, a separate pre-execution `NEON-S02-D2-PROTOCOL.md` + `NEON-S02-D2-COMMITMENT-MANIFEST.json` will be sealed BEFORE running `S02-D2` ranking interventions. If frozen neural observers fail the inference-only gate, preserve the negative results and return a scoped learned-readout proposal (zero training executed).
