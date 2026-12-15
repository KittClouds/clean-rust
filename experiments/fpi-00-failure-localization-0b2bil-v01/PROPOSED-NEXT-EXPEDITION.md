# FPI-00 · Proposed Next Expedition: Stage `0B.2B-II` — Multi-Rule Curriculum & Diversity Scaling (`DESIGN_ONLY` — `HOLD`)

- **Document Role:** `design_commission` (`execution_authorized: false`, `Qualification: HOLD`)
- **Predecessor Run:** `FPI-00-0B2BI-LOCALIZE-V01` (`Outcome C` on `P0`, **`Outcome D` on `P1`**)
- **Prepared by:** Antigravity for Scientist 1 & Owner review
- **Status:** `design_pending_review` — **NO training, tuning, or `DEV_CONFIRM` is authorized.**

---

## 1. Scientific Foundation Established by Stage 0B.2B-I-L

Failure localization cleanly eliminated ABI bugs, gradient death, expressivity failure (`Gate 02` rank-1 exact witness + `L3 = 100%`), and inability to condition behavior on `P` (`P1 L4 = 99.91%–100.0%` in `120` updates, collapsing to `49.74–50.43%` when zeroing `P`, while `P0` failed `L4` sequentially at `66.93%` / `56.25%` due to query-step `0.5*M_old + 0.5*obs_v` erosion).

Thus the original `135`-rule `0B.2B-I-P` failure is localized to **multi-rule meta-acquisition generalization**: how to scale `P1`'s proven 2-rule switch (`99.9–100%`) across `135 -> 27` disjoint $\mathrm{GF}(3)^4$ rules without memorizing training-rule identities or starving early meta-learning gradients.

---

## 2. Proposed `DESIGN_ONLY` Scope for Stage `0B.2B-II` (`TRAIN/TUNE` Only)

1. **Progressive Rule-Count & Support Ladder (`2 -> 6 -> 18 -> 54 -> 135` authorized `DEV_TRAIN` rules):**
   - Measure the exact onset curve of rule-generalization breakdown (and track `eff_rank_2(P)`, linear probe coefficient decoding `Gate 03`, and `TUNE` rank-5 NLL) on **unchanged `P1_PlasticCTM_FastP_T4_W64`**.
   - Compare: (a) direct `135`-rule training at matched extended optimizer horizon vs (b) progressive rule-diversity curriculum starting from paired slope-contrast clusters (like `L4`) and expanding across slopes.
2. **Optional Secondary Memory Audit (`DESIGN_ONLY` Concept):** Separate diagnostic evaluating whether disabling query-phase observation blends into `M` (keeping `is_fb=False` read-only during queries) closes `P0`'s `L4` sequential-vs-independent gap (`0.669 -> 0.916`) under a dedicated clean ablation.
3. **Strict Guardrails:** `DEV_CONFIRM_0B2B` (`54` sealed rules) remains untouched until `DEV_TUNE_0B2B` multi-rule out-of-distribution generalization clears pre-registered acquisition and causal-`P` gates.
