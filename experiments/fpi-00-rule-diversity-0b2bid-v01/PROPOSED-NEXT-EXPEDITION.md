# FPI-00 · Proposed Next Expedition: Stage `0B.2B-II` — Structured Acquisition Algorithm & Compositional Architecture Review (`DESIGN_ONLY` — `HOLD`)

- **Document Role:** `design_commission` (`execution_authorized: false`, `Qualification: HOLD`)
- **Predecessor Run:** `FPI-00-0B2BI-DIVERSITY-V01` (`Decision_E_No_Useful_Acquisition_Improvement`)
- **Prepared by:** Antigravity for Scientist 1 & Owner review
- **Status:** `design_pending_review` — **NO training, tuning, horizon extension, or `DEV_CONFIRM` is authorized.**

---

## 1. Scientific Closure of Unchanged `W64 PlasticCTM` Scaling on `E2-OP`

Across three rigorous developmental expeditions (`0B.2B-I-P`, `0B.2B-I-L`, and `0B.2B-I-D`), we now hold a complete mechanistic picture:
1. **Substrate, ABI & Transport:** Verified defect-free (`Gate 00` 12/12, exact `100%` `GF(3)` parity, active label transport & non-vanishing gradients).
2. **Capacity vs Inductive Bias:** `PlasticCTM_FastP_T4_W64` easily solves a fixed modular rule (`L3 = 100%`), selects cleanly between high-frequency seen rules using `P` (`D0/D1 L4 = 97.9–99.7%`, collapsing under `CI-B` Zero-`P`), retains `S2` cleanly all the way to `S135` without catastrophic forgetting (`98.4–100.0%`), and even reaches full numerical rank `8/8` (`eff_rank_2 = 2.11–2.42`).
3. **Where It Stops (`Decision E`):** Gradually widening diversity `2 -> 6 -> 18 -> 54 -> 135` (`D0`), matching total rule frequencies in shuffled order (`D1`), or uniform `S135` (`D2`) across `600` updates (`21,600` episodes each) does **not** induce compositional inference of unseen rules (`E1 = 0.326–0.348`, `TUNE_orig r5 = 0.316–0.333`, `TUNE_fr = 0.306–0.341`, zero causal `P` benefit OOD).

Instead of solving for `(w, b)` systematically from `(x, y)` pairs, end-to-end gradient descent routes high-frequency anchors through `P` as an associative selector and treats low-frequency rules (`#3..#135`) as noise.

---

## 2. Candidate Research Directions for `DESIGN_ONLY` Scientist 1 Review

1. **Compositional Modular Readout & Additive Key-Value Basis Design:** Examine why a single continuous `tanh/GRU -> P z -> out_head` loop fails to compose coordinate-wise modular arithmetic `(w0 x0 + ... + b) mod 3` for novel `w`, relative to Gate 02's constructive `z(x)` / modular inner-product structure (e.g., whether periodic/Fourier or bilinear coordinate-factored interactions are needed for zero-shot `GF(3)` binding without memorizing rule IDs).
2. **Episode-Level Elimination / Auxiliary Coefficient Supervision (`DESIGN_ONLY`):** Test whether meta-learning requires an explicit support-end latent invariant objective (or step-wise posterior filtering loss over the `4`-coordinate space during developmental training ONLY—never exposed at test time) before the fast-weight update converges onto a general solver rather than rule-slot lookup.
3. **Strict Boundary:** `DEV_CONFIRM_0B2B` (`54` rules) remains permanently sealed; no further `PlasticCTM_FastP_T4_W64` training or curriculum sweeps on `E2-OP` without a new structural design commission.
