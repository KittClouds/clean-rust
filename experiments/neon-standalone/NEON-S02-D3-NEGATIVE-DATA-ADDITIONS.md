# NEON-S02-D3 Negative-Data Ledger Additions

Appended strictly in accordance with the `NEON-STANDALONE` negative-data preservation contract (all prior `S00`, `S01`, `S02-A`, `S02-B`, and `S02-D1/D2` entries preserved untouched).

---

### `ND-S02D3-01` — Weak Bounded Intervention Scales (`beta = 0.25/0.35`) and Distractor-Demotion-Only Cannot Reach `83.1613%` Over `B3` Even Under a Visibility-Aware Oracle
- **Source:** [s02d3_visibility_aware_oracle.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3_visibility_aware_oracle.json) (`AMD-10`)
- **Finding:** On the frozen `543`-pair `F01_MultiEnt_B20` inventory with `body_only` visibility gating (abstaining on open factual-direction pairs `Q16/18/19/20`), demoting `body_only`-resolvable incompatible semantic distractors alone reaches only `80.60%` over `B3` (`-2.56 pp` below `83.1613%`), and even a 100%-accurate 3-state compatibility oracle reaches only `82.50%` at `beta = 0.25` and `83.09%` at `beta = 0.35` over `B3`. Reaching `>= 83.1613%` mathematically requires both compatibility/sufficiency discrimination AND an intervention scale `beta >= 0.50` (`86.08%` / `85.18%` over `B3`; `87.95%` / `87.51%` over `B5`).

### `ND-S02D3-02` — `12 / 13` of `B3` and `B5` `role_reversal` Inversions Are Single-Pair `body_only`-Underdetermined
- **Source:** [s02d3_amd07_pq_crosstab.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3_amd07_pq_crosstab.json) (`AMD-07`)
- **Finding:** Across all `98` committed fixed pairs `P_q`, `12` of `B3`'s `13` (and `12` of `B5`'s `13`) `role_reversal` inversions fall in the open factual-direction subset (`Q16: 4`, `Q18: 6`, `Q20: 2`) where neither opposing assertion can be falsified from a single `(q, d_body)` pair alone. Only **`1`** `role_reversal` inversion (`Q17: DOC-095 vs DOC-116`) is resolvable from `body_only`. Any single-pair `body_only` scoring model claiming to repair >1 of those 13 inversions is leaking title cues or guessing factual priors.

### `ND-S02D3-03` — Parallel Uncoupled Multi-Head Readouts Fail Strict Unseen-World Counterfactual Consistency (`G2 < 70%`)
- **Source:** [s02d3a_acquisition_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3a_acquisition_results.json), [s02d3a_counterfactual_diagnosis.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3a_counterfactual_diagnosis.json)
- **Finding:** All `9` matched arms failed the precommitted `G2 >= 70.0%` counterfactual consistency gate across full `F01`, `F02`, and `F09` groups on unseen worlds (`W9–W10`) and unseen templates (`T_test`): `D3-CPU-Combined = 55.56%`, `D3-LFM3-Frozen = 50.00%`, `D3-LFM3-TokenInteraction = 44.44%`, `D3-UB-TokenInteraction = 25.00%`, `D3-UB-Frozen = 16.67%`. Root cause on `D3-LFM3-Frozen`: the independent parallel `z_compatibility` head contradicted its own `z_role` head (`94.44%` accurate on `F01`) on `15` reversed `F01` items; diagnostic axis-violation veto recovered `50.00% -> 69.44%` (`25/36`) with zero retraining. Per pre-registration, `D3b` was held without touching Neon DEV.

### `ND-S02D3-04` — Frozen `UltraBERT-150M` Trails Both `LFM3-1.7B-Base` and Learned `48`-Dim CPU Controls; Cosine Token-Interaction Summary Stats Do Not Help `LFM3`
- **Source:** [s02d3a_acquisition_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3a_acquisition_results.json)
- **Finding:** On unseen `W9–W10 / T_test`, `D3-UB-Frozen` (`77.27%` compat, `16.67%` raw CF, `70.3%` `F10` F1) substantially trailed both `D3-LFM3-Frozen` (`89.14%` compat, `50.00%` raw CF, `100.0%` `F10` F1) and `D3-CPU-Combined` (`87.63%` compat, `55.56%` CF, `100.0%` `F10` F1). Appending `24`-dim `M_ij = cos(h_i^q, h_j^d)` token-interaction summary statistics slightly helped `UltraBERT` on `F10` (`70.3% -> 76.9%`) and CF (`16.7% -> 25.0%`), but degraded `LFM3-Frozen` (`89.14% -> 87.63%` compat, `50.0% -> 44.4%` raw CF, `69.4% -> 58.3%` axis-veto CF).

### `ND-S02D3-05` — Pure Linear Probes Are Insufficient for Cross-Axis Relational Compatibility Over Frozen Span Pooling
- **Source:** [s02d3a_acquisition_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3a_acquisition_results.json)
- **Finding:** Across all non-trivial feature sets, linear readouts trailed the bounded 1-hidden-layer MLP (`h=128`) by large margins on independent `dev_select` (`W7–W8 / T_dev`): `D3-LFM3-Frozen` `76.29% -> 89.48%` (`+13.19 pp`), `D3-UB-Frozen` `61.26% -> 69.56%` (`+8.30 pp`), `D3-CPU-Combined` `83.86% -> 89.69%` (`+5.83 pp`). Relational compatibility across heterogeneous query operations is not cleanly linearly separable from frozen mean-pooled span vectors alone.
