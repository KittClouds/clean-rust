# Selective Correction Contract (`Stages B3 & B3-B`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Modules:** `src/eligibility/mod.rs`, `src/regime/mod.rs`

## 1. Non-Probabilistic Factor Separation

For each `(target t, witness w)` pair, `src/eligibility/mod.rs` computes four bounded operational factors (`WitnessFactorScores`) without claiming an uncalibrated probability product:
- `c_w` in `[0.0, 1.0]`: Frozen Pass-1 witness reliability (`0.35 * q + 0.40 * best_tp + 0.25 * margin` for typed witnesses).
- `r_tw` in `[0.0, 1.0]`: Operational relationship strength * recency factor.
- `i_tw` in `[0.0, 1.0]`: Target situational vulnerability/need (`1.0` for `EntityTypeUnknown`; scaled lower for low-margin `EntityTyped`; `0.0` when preserved).
- `a_tw` in `[-1.0, 1.0]`: Agreement/conflict diagnostic between witness hypothesis and target frozen disposition.

## 2. Selective Correction Policies (`SP0..SP7`)

| Policy | Mechanism |
| :--- | :--- |
| `SP0_NONE` | Disabled (`g_entity = 0.0`, `Delta = 0.0`); bit-for-bit identical to `DVRVGEN2` (`RV_E2`/`RV_E3`) |
| `SP1_NAIVE_NEAREST` | Applies nearest eligible typed witness directly to admitted targets (damage baseline) |
| `SP2_STRONGEST` | Selects single strongest witness `argmax (c_w * r_tw >= theta_strong)` |
| `SP3_CONFIDENCE_WEIGHTED` | Aggregates `c_w * r_tw` across up to `k_read` witnesses |
| `SP4_COMPETING_ABSTENTION` | Abstains (`g_entity = 0.0`) whenever `DR6` competing hypotheses, `AQ7` conflict, or runner-up support `>= conflict_ratio * best` is detected |
| `SP5_MULTI_WITNESS_AGREEMENT` | Requires `>= 2` agreeing independent witnesses or `1` high-reliability (`c_w >= 0.68`) exact/alias witness with zero conflict |
| `SP6_CONTRADICTORY_CORRECTION` | Also overrides low/mid-confidence (`best_tp < 0.72`) local `EntityTyped` predictions contradicted by unanimous strong witnesses (`share >= 0.80`) |
| `SP7_SELECTIVE_PRESERVATION` | Strictly preserves `EntityOutOfOntology` (`U4`) and confident frozen `EntityTyped` decisions (`best_tp >= 0.55` or `margin >= 0.22`), intervening selectively on `EntityTypeUnknown` and low-margin spans |

## 3. Core Invariants

1. **Zero-Evidence Invariant:** `g_entity == 0.0 => delta_z_e == 0.0 && delta_z_t == [0.0; 4] && delta_z_u == 0.0`. When all deltas are zero (or `SP0`/`DR0`), frozen `DVRVGEN2` logits, probabilities, `BC1`, `U4`, `tau_defer`, and `RecognitionDisposition` are preserved bit-for-bit.
2. **BC1 & DVRVGEN2 Weight Immutability:** Frozen `DVRVGEN2` weights (`w_e, w_t, w_u`), thresholds (`tau_exist=0.24`, `tau_u=0.50`, `tau_defer=0.40`), `P6`, and `BC1` boundary competition (`tok_len >= 4`, `q_inner > q_outer + 0.08`) are never redesigned or refit.
3. **Anti-Self-Reinforcing Writes:** Corrected outputs never re-enter memory; target self and overlapping byte intervals are excluded from witness corroboration.
4. **Causal vs Offline Modes:** Supports `CausalPrefixOnly` (`M_t = A(x_1..x_{t-1})`, read before own write) and `OfflineSymmetric` (Pass-1 frozen complete, reading non-overlapping earlier & later witnesses).
5. **Stage B5 Regime Hook (`RG0..RG3`):** Computes modulation strictly from observable document statistics (`cap_ratio`, `mention_density`, `sentence_len_cv`, `lexical_novelty_ttr`, `section_transitions`, pass-1 `ooo_fraction`, `repeat_surface_fraction`) with zero source-family or gold access.
