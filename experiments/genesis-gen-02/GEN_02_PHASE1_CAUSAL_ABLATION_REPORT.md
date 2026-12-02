# GENESIS-GEN · GEN-02 Phase 1 Causal Ablation Report (`Blocks A–E`)

**Disposition:** `GEN_02_PHASE_1_CAUSAL_ABLATIONS_COMPLETE_READY_FOR_DUAL_SCIENTIST_REVIEW`  
**Authorized Scope:** Blocks `A–E` isolated causal ablations only (`phase2_authorized: false`, `prospective_consumed: false`).  
**Parity Verification:** `488/488` (`100.0%`) exact top-24 menu parity vs unmodified `neon_lexical_substrate` (`max_abs_score_diff = 7.63e-06`); canonical `phoenix-lexical-qps` (`4daf48d04c`) clean.  
**Prediction Custody:** Original [GEN_02_SCIENTIST_PREDICTIONS_V01.json](file:///C:/code land/clean-rust/experiments/genesis-gen-02/GEN_02_SCIENTIST_PREDICTIONS_V01.json) preserved untouched (`sha256 = a9236a904dc0648025cf55cfe649cf08abadf6a33ab0a46186498d1328130ff4`); revised bounds logged transparently in [GEN_02_SCIENTIST_PREDICTIONS_ADDENDUM_V02.json](file:///C:/code land/clean-rust/experiments/genesis-gen-02/GEN_02_SCIENTIST_PREDICTIONS_ADDENDUM_V02.json) (`blinded_independent_provenance: false`).

---

## 1. Headline Findings Across Blocks A–E (`n = 416` Observable, `52` Configs)

| Config / Representative | Block | Bracket | `Comp@B` (`Δ vs A0`) | `nDCG@10` (`Δ vs A0`) | `Sens` (`Pas`) | `G5_LEN` (`Comp`/`nDCG`) | Max `Idx` Ratio | `p95` Ratio (`us`) | Hard Floors |
| :--- | :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| `A0_INCUMBENT` | `ANCHOR` | `NAKED_LEXICAL_POS` | 0.6731 (+0.0000) | 0.6981 (+0.0000) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.000x | 1.00x (112.7) | PASS |
| `A5_EXHAUSTIVE_POOL` | `BLOCK_A_CTRL` | `NAKED_LEXICAL_POS` | 0.6731 (+0.0000) | 0.6981 (+0.0000) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.000x | 0.83x (93.1) | PASS |
| `M01.1_lam0p75` | `BLOCK_A` | `NAKED_LEXICAL_POS` | 0.6731 (+0.0000) | 0.6981 (+0.0000) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.000x | 1.08x (121.2) | PASS |
| `M01.2_a0p10_b0p25` | `BLOCK_A` | `NAKED_LEXICAL_POS` | 0.7692 (+0.0961) | 0.6981 (+0.0000) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.000x | 0.76x (86.0) | PASS |
| `M01.3_l0p25_a0p10_b0p25` | `BLOCK_A` | `NAKED_LEXICAL_POS` | 0.7692 (+0.0961) | 0.6981 (+0.0000) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.000x | 1.21x (136.6) | PASS |
| `M02.1_idf1p00` | `BLOCK_B` | `NAKED_LEXICAL_POS` | 0.6731 (+0.0000) | 0.6981 (+0.0000) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.000x | 0.95x (107.5) | PASS |
| `M02.2_e0p5_f0p10` | `BLOCK_B` | `NAKED_LEXICAL_POS` | 0.6731 (+0.0000) | 0.6981 (+0.0000) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.000x | 1.05x (118.3) | PASS |
| `M03.1_tw1p25_da0p50` | `BLOCK_B` | `NAKED_LEXICAL_POS` | 0.7308 (+0.0577) | 0.7165 (+0.0184) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.000x | 0.96x (108.4) | PASS |
| `C0_ORDER_ZERO` | `BLOCK_C_CTRL` | `NAKED_LEXICAL_POS` | 0.6731 (+0.0000) | 0.6768 (-0.0213) | 0.0000 (0.0000) | 1.0000/1.0000 | 1.000x | 0.95x (107.1) | PASS |
| `C1_PROX_ZERO` | `BLOCK_C_CTRL` | `NAKED_LEXICAL_POS` | 0.6731 (+0.0000) | 0.6981 (+0.0000) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.000x | 0.99x (112.0) | PASS |
| `M05.1_within_seg` | `BLOCK_C` | `NAKED_LEXICAL_POS` | 0.6731 (+0.0000) | 0.6981 (+0.0000) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.000x | 1.00x (112.9) | PASS |
| `M05.1_max_seg_win6` | `BLOCK_C` | `NAKED_LEXICAL_POS` | 0.6731 (+0.0000) | 0.6946 (-0.0035) | 0.7000 (0.0000) | 1.0000/1.0000 | 1.000x | 1.26x (141.8) | PASS |
| `M05.2_w6_b0p85` | `BLOCK_C` | `NAKED_LEXICAL_POS` | 0.6731 (+0.0000) | 0.7123 (+0.0142) | 1.0000 (1.0000) | 1.0000/1.0000 | 1.045x | 1.35x (152.2) | PASS |
| `M04.1_alias_q0p75` | `BLOCK_D` | `NAKED_LEXICAL_POS` | 0.7668 (+0.0937) | 0.7772 (+0.0791) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.897x | 1.07x (120.5) | PASS |
| `M04.1_alias_q0p85` | `BLOCK_D` | `NAKED_LEXICAL_POS` | 0.8053 (+0.1322) | 0.8157 (+0.1176) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.897x | 0.98x (110.6) | PASS |
| `M04.2_morph_q0p75` | `BLOCK_D` | `NAKED_LEXICAL_POS` | 0.6731 (+0.0000) | 0.6981 (+0.0000) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.039x | 0.97x (109.8) | PASS |
| `D3_COMPOUND_PLUS_MORPH` | `BLOCK_D_CTRL` | `NAKED_LEXICAL_POS` | 0.8053 (+0.1322) | 0.8157 (+0.1176) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.910x | 1.00x (112.5) | PASS |
| `M06.2_text_f0p10` | `BLOCK_E` | `NAKED_LEXICAL_POS` | 0.6923 (+0.0192) | 0.7351 (+0.0370) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.000x | 0.99x (112.1) | PASS |
| `M06.2_text_f0p25` | `BLOCK_E` | `NAKED_LEXICAL_POS` | 0.6731 (+0.0000) | 0.7270 (+0.0289) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.000x | 0.96x (107.9) | PASS |
| `M06.1_hard_filter` | `BLOCK_E` | `OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META` | 0.6923 (+0.0192) | 0.7351 (+0.0370) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.059x | 0.96x (107.8) | PASS |
| `M06.1_soft_floor_0p05` | `BLOCK_E` | `OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META` | 0.6923 (+0.0192) | 0.7351 (+0.0370) | 0.8000 (0.0000) | 1.0000/1.0000 | 1.059x | 1.06x (120.0) | PASS |

> [!IMPORTANT]
> **Information-Bracket Separation (`M06.1`):** `M06.1_hard_filter` and `M06.1_soft_floor_0p05` reside strictly inside `OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META` (using structured `validity_from_ms`, `validity_to_ms`, `revision_group`) and must NEVER be compared directly as like-for-like peers against metadata-blind `NAKED_LEXICAL_POS` candidates.

---

## 2. Mechanism-Level Causal Conclusions & Falsifications

- **Block A (`M01` + `A5` Pool Depth Control):**
  - `A5_EXHAUSTIVE_POOL` and all `M01.1` (`lambda in {0.25, 0.50, 0.75}`) scored `0.0000` gain on `G3` (`cset_at_24 = 0.0000`, `Comp@B = 0.0000`), directly triggering Scientist 1's `V01` falsification and confirming Scientist 2's wrong-witness saturation hypothesis (4 high-coverage stale drafts match 4/5 query groups and saturate `M_pool` before complementary valid pairs enter the packed budget). Honest revised intervals `[0.00, 0.70]` / `[0.00, 0.80]` in `ADDENDUM_V02` bracketed the `0.0000` outcome.
  - `M01.2` (`alpha in {0.10, 0.25} x beta in {0.25, 0.50}`) uniformly rescued all `40/40` `P5PackingFailure` cases (`G2_MULTI` `16/16`, cleanroom `G5_FLOOD` `24/24`, overall `Comp@B` `0.6731 -> 0.7692`, `+0.0962`) while holding `G5_BOILERPLATE_LENGTH_SHIFT` at `1.0000 / 1.0000`.
  - `M01.3` (pure composition without extra damping) matched `M01.2` identically (`0.7692`, zero G2/G5 regression) with `0.0000` additional `G3` lift and higher `p95` latency (`142–171 us` vs `82–110 us` for `M01.2`).
- **Block B (`M02`, `M03`):**
  - `M02.1` (`idf_blend in {0.50, 1.00}`) and `M02.2` (`coverage_exponent in {0.5, 1.0, 1.5} x coverage_floor in {0.10, 0.20}`) produced `0.0000` delivery delta (`Comp@B = 0.6731`). `M02.1` is falsified cleanly: normalized bounded rarity mass cannot overcome 28-doc high-TF term repetition in `G5_FEASIBLE_FLOOD_PRESSURE`. `M02.2` confirms Scientist 2's prediction that G3 failures are score-sum inversions after passing the coverage floor.
  - `M03.1` (`doc_total_len_damp_alpha >= 0.25`) rescued all `24/24` cleanroom `G5_FLOOD` queries (`Comp@B` `0.6731 -> 0.7308`, `nDCG@10` `0.6981 -> 0.7165` at `alpha=0.50`) **without** breaking the `G5_BOILERPLATE_LENGTH_SHIFT` ancestor floor (`1.0000 / 1.0000` across every grid point).
- **Block C (`C0`, `C1`, `M05.1`, `M05.2`):**
  - `C0_ORDER_ZERO` proves `order_weight` drives `100%` of baseline `true_bag_identical` sensitivity (`0.8000 -> 0.0000`); `C1_PROX_ZERO`, `C1_PHRASE_ZERO`, and `C1_SEGMENT_ZERO` show `0.0000` impact on `GEN-00 v02`.
  - `M05.1_within_seg` preserved `32/32` non-passive pairs (`0.8000` sensitivity), whereas `M05.1_max_seg_win6` **regressed** G2 sensitivity (`0.8000 -> 0.7000`, `28/32` non-passive) by matching spurious cross-clause 6-token windows.
  - `M05.2` (`w in {6, 8} x bonus in {0.85, 1.00}`) eliminated all `8/8` passive-voice strict ranking inversions (`passive` `0.0000 -> 1.0000`, `overall sens` `0.8000 -> 1.0000`, `nDCG@10` `0.6981 -> 0.7123`), incurring explicit `helper_index_bytes = 11088 B` (`1.045x` ORD), `24809` helper lookups, and `15488 B` max scratch.
- **Block D (`M04.1`, `M04.2`, `D3`):**
  - `M04.1` (`id:<p0>|<p1>|...`) passed all boundary, suffix, exact-literal-preference, and non-substitution unit lock checks and elevated `Comp@B` `0.6731 -> 0.8053` (`+0.1322`, `nDCG@10` `0.6981 -> 0.8157` at `q=0.85`; `+0.0937` at `q=0.75`), bounded at `1.170x` ORD / `1.654x` TX / `1.897x` GE (`< 2.0x` ceiling).
  - `M04.2` (`q in {0.65, 0.75}`) alone had `0.0000` `Comp@B` delta because 12 distractors per `G1_MORPH` query contain exact literal query verbs (`q=1.0 > q=0.75`), confirming Scientist 2's mechanism model.
- **Block E (`M06.1` separate bracket, `M06.2`):**
  - `M06.1` (`OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META`) achieved `stale_evidence_exclusion_rate = 1.0000` on `G6` (`G6_IMPLICIT nDCG@10` `0.5000 -> 1.0000`, `G6_EXPLICIT Comp@B = 1.0000`) and lifted `G3` `0.0000 -> 0.2000` (`8/40`) while leaving the remaining `32/40` `G3` queries unrescued without `M01`.
  - `M06.2` (`f=0.10`) lifted `G6_IMPLICIT nDCG@10` `0.5000 -> 1.0000` and overall `Comp@B` `0.6731 -> 0.6923` (`G6` `Comp@B` `1.0000`), while standing down cleanly on `revision_1/2` and comparative intents (`0` regressions on `G6_EXPLICIT`).

---

## 3. All Floor Checks & Next Governance Gate

- **Hard Floor Summary Across All `52` Configs:** `52/52` passed every competence, resource (`<= 2.0x IndexBytes`, `<= 3.0x` same-harness `p95`, `0` warm alloc growth), `G5_BOILERPLATE_LENGTH_SHIFT` (`>= 0.9375 Comp@B, >= 0.90 nDCG@10`), `G-A` non-collapse, hard sentinel invariants (`A1..A4`, `P1`, `Complete` = `14/14`), and `0.0000` unobservable score.
- **Floor Audit Failures (`0`):** None.
- **Next Gate:** Dual-scientist review of these Phase 1 ablations and explicit **Owner Phase 2 GO** before executing any bounded comparative discovery trajectory (`OPT-DEV-ORD` vs `OPT-DEV-POOLED` vs `OPT-GEN`). Phase 2 and prospective evaluation remain unexecuted.
