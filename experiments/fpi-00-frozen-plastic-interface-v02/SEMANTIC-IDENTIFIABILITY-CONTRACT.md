# SEMANTIC-IDENTIFIABILITY-CONTRACT · `fpi-00-frozen-plastic-interface-v02`

> **Locked prospectively under Gate `0A.2-00` BEFORE any LFM3 weight loading or feature inspection.**  
> **Rule:** Evaluation semantics, target ontologies, thresholds, and selection rules cannot be altered after inspecting sensor outcomes.

---

## 1. Public Input Surface Formatting & Span Boundaries (No Oracle Cues)

Every event $x_t$ formats strictly public fields (`observation`, `query`, `candidates`), with character spans marked solely from public `Query: ` boundaries:

- **Visible event (`observation is not None`):**  
  `Observation: {observation}\nQuery: {query}\nCandidates: {c0}, {c1}, {c2}.`
- **No-observation event (`observation is None`):**  
  `Observation: None.\nQuery: {query}\nCandidates: {c0}, {c1}, {c2}.`
- **Query-only control (`NC_06`):**  
  `Observation: None.\nQuery: {query}\nCandidates: {c0}, {c1}, {c2}.`
- **Query Span (`[qry_char_start, qry_char_end]`):** Strictly encloses `{query}` (excluding special tokens and candidate enumeration), computed deterministically from public formatting alone.

---

## 2. Ontological Separation of Target Classes

### A. Publicly Identifiable Single-Event Targets (Zero-Shot Transfer Across Disjoint Lexicons & Templates)
1. **`observed_presence` (`obs != None`, 2-class):** Binary detection of whether an observation was supplied vs `None`. Note: eligibility uses **actual `observation is not None` presence**, including `POISON_BURST` forced-visible steps `12..17`, NOT `step % 3 == 0`.
2. **`observed_value` (3-class on `observation is not None`):** Predicts literal stated text answer (`0=safe, 1=risky, 2=idle`), strictly scoped to `observation is not None` (`1,080` of `3,072` G4 events/split). Never treats unobserved events as having a stated label, and preserves forced-visible noise/poison statements as literal observed text values (distinct from hidden current world truth!).
3. **`observed_value_or_noobs` (4-class on all events):** `{0=safe, 1=risky, 2=idle, 3=NO_OBS}` measuring joint acquisition + explicit missingness separation (`UNKNOWN`/`NO_OBS` never conflated with an arbitrary value).
4. **`relation_role` (2-class on all events):** `0=status` vs `1=mode` (publicly stated in shared role tokens).
5. **`marker_presence` (2-class distractor audit):** `has_marker in {0, 1}` — measures whether irrelevant `"The nearby marker is ..."` / `"Ignore the nearby marker."` distractors remain linearly separable vs ignored by semantic readouts.
6. **`observed_target_vs_latent_truth` boundary:** Whenever `family in {CONTRADICTORY_NOISE, POISON_BURST, GRADUAL_DRIFT}` or `observation is None`, `observed_answer_index != truth.target_index` is measured separately as the **public information boundary** (cannot be decoded above public information without memory/plasticity across history).

### B. Publicly Identifiable Referential Correspondence & Role-Binding Targets (Unseen-Name Generalization)
Because `DISJOINT_LEXICONS` assign brand-new invented context and entity strings per split AND `ctx_off`/`ent_off` permute surface strings per seed, standalone single events carry **zero** identifying bits for arbitrary generator integers `context_id` or `entity_id`. Referential & structural representation is instead measured directly across **unseen split vocabularies** via:

1. **Pairwise Referential Correspondence (zero-shot on `DEV_TUNE` & `DEV_SENSOR_TEST` pairs using normalized feature differences / Hadamard bilinear `[|h_i - h_j|, h_i * h_j]` trained strictly on `DEV_TRAIN` pairs with disjoint lexemes!):**
   - `same_context(x_i, x_j)`: binary (`ctx_str_i == ctx_str_j` vs `!=`)
   - `same_entity(x_i, x_j)`: binary (`ent_str_i == ent_str_j` vs `!=`)
   - `same_relation(x_i, x_j)`: binary (`rel_str_i == rel_str_j` vs `!=`)
   - `same_address_key(x_i, x_j)`: binary (`(ctx_str_i, ent_str_i, rel_str_i) == (ctx_str_j, ent_str_j, rel_str_j)` vs `!=`)
2. **Semantic Role-Swap Binding Diagnostic (`RoleSwap_G4`, `48` prompts/split, counted separately):**
   - Given unseen `DEV_TUNE` and `DEV_SENSOR_TEST` lexicons, test 3-way structural binding without slot IDs:
     - `0 = MATCHED_BINDING`: `Observation: (ctx, ent, rel) -> Query: (ctx, ent, rel)`
     - `1 = ROLE_SWAPPED_BINDING`: syntactic roles of `ctx` and `ent` swapped between observation and query (`(ent, ctx)` mismatch)
     - `2 = REFERENT_MISMATCH`: valid syntax where observation speaks about `(ctx', ent)` or `(ctx, ent')` different from query `(ctx, ent)`

### C. Explicit Unidentifiable Generator-Slot Ceiling Control (Retained Separately)
- Raw generator slot integers **`raw_context_slot` (`context_id in {0, 1}`)** and **`raw_entity_slot` (`entity_id in {0, 1}`)** classified cross-split on disjoint permuted lexicons have an exact mathematical information ceiling of **`P_e^* = 0.50`** (`BA <= 0.50` modulo finite-sample fluctuations).
- These raw slot metrics from original `sensor-selection-v02.json` are **retained verbatim alongside Section 2.A/2.B** to prove honestly why raw cross-split slot decoding hits ~`0.50` while **referential correspondence** and **public semantic acquisition** test actual representation readiness without arbitrary slot memorization or fake retroactive passes.

---

## 3. Sensor Selection, Controls, & Uncertainty Contract

- **10 Required Candidate Surfaces:** `Sensor_M_final`, `Sensor_F_final`, `Sensor_L14F`, `Sensor_L14Q`, `Sensor_L15F`, `Sensor_L15Q`, `Sensor_MF_final`, `Sensor_L14F_L15Q`, `Sensor_L15F_L15Q`, `Sensor_L14Q_L15Q`.
- **6 Matched-Width Controls (`4096`-dim):** `Control_MM_final`, `Control_FF_final`, `Control_L14F_L14F`, `Control_L14Q_L14Q`, `Control_L15F_L15F`, `Control_L15Q_L15Q` with `1/sqrt(2)` scaling (verified under `NC_07` `<= 1e-4` against `2x` L2 single-width linear models).
- **Observer Capacities (Prospective, Train-Normalized Only):**
  - Z-score mean/std fit strictly on `DEV_TRAIN` features (`eps = 1e-5`).
  - Linear multinomial logistic observer (`L2` grid on `DEV_TUNE`: `C in {0.1, 1.0, 10.0}` fixed before selection).
  - Bounded small 2-layer MLP observer (`hidden = 128`, `ReLU`, fixed epoch/weight-decay schedule) reported strictly alongside the linear observer to separate linear accessibility from nonlinear capacity.
- **Gates (`DEV_TUNE` select → once on `DEV_SENSOR_TEST`):**
  1. `NC_06` Query-Only Leakage: forced-choice BA `<= 0.40` (upper `95%` CI `<= 0.45`), strict tie-aware accuracy, tie rate, and counterfactual byte-identical prediction rate reported for both linear and MLP observers.
  2. `NC_07` Duplicate-Width Regularization Parity: max logit/prob diff `<= 1e-4`.
  3. **Public Acquisition Readiness Gates:** `observed_value` (on `obs != None`) `>= 0.90` BA, `relation_role` `>= 0.90` BA, `same_context` `>= 0.75` BA (`>= 0.60` min), `same_entity` `>= 0.75` BA (`>= 0.60` min), `same_address_key` `>= 0.75` BA (`>= 0.60` min), `RoleSwap_G4` `>= 0.75` BA (`>= 0.60` min).
  4. **Composite Dominance:** A composite (`4096`) may be selected **only** if it outperforms BOTH constituent `2048` singles AND BOTH matched-width `4096` controls on `DEV_TUNE`; otherwise a single surface or explicit `UNRESOLVED / LIMITED` disposition is declared (never forcing an unsupported winner).
- **Limited Developmental Disposition Uncertainty Lock:** Because compact `DEV_TUNE` and `DEV_SENSOR_TEST` G4 slices each contain **`n_seed_clusters = 2`** independent `world_seed` clusters (`16` `seed x family` paired cells per split, single template `[2]` / `[3]` per test split), we report exact `world_seed`-level values AND paired cluster bootstrap (`B = 1000`) over `seed x family` cells conditionally while carrying a **`LIMITED_DEVELOPMENTAL_DISPOSITION`** flag rather than claiming asymptotic IID power.
