# FPI-00 Stage 0B.2B-I-EL — Prospective Next Expedition (`DESIGN_ONLY`, `HOLD`)

**Authorization Requested (Pending Owner/Scientist Review):** `DESIGN_ONLY` (`Execution: NOT AUTHORIZED`, `Qualification: HOLD`, `DEV_CONFIRM` remains sealed).

## 1. Scientific Motivation From Stage `0B.2B-I-CM`

Stage `0B.2B-I-CM` cleanly resolved three hypotheses simultaneously:
1. Pairing **explicit modular composition (`conv3`)** with **offline auxiliary coefficient supervision (`lambda_aux = 0.20`)** turns `PlasticCTM_FastP_T4_W64` into a causal fast-weight acquirer on **unseen `DEV_TUNE` operations** under canonical augmented support (`K_M11`: `0.6343 / 0.5515` acc, `P` causal utility `+0.3697 / +0.2868` nats, `Decision B + D`).
2. However, **even `K_M11` fails completely on arbitrary informative rank-`5` support (`TUNE_R = 0.3328 / 0.3374`, `Decision C`)**, and **ALL `8` fits trained directly on `Branch R` remain at uniform chance (`0.325–0.340`, `Decision F`)**.
3. Why? Arbitrary non-canonical systems require computing algebraic linear combinations across observations ($a(x_t) \cdot \omega \equiv y_t \pmod 3$), which unordered/single-step local writes in `M[8]` / rank-1 `P` do not spontaneously perform in `300` updates.

## 2. Recommended Next Commission (`FPI-00 Stage 0B.2B-I-EL`: Structured Elimination / Constraint-Transform Acquisition)

Before touching Stage II Separation or any `DEV_CONFIRM` rule, commission a **bounded `DEV_TRAIN/TUNE` design & algorithm study** investigating:
1. **Learnable Public Constraint-Transformation Interface (for `Branch R`):** Either incremental finite-field Gaussian-state transitions over `(A_rref | y_rref)` or differentiable factor-graph / belief-propagation message passing over the `5` latent variables `(w0..w3, b)` on public `(x_t, y_t)` pairs, testing whether structured constraint accumulation unlocks arbitrary `Branch R` (`>= 0.70` acc) without sacrificing `PlasticCTM` fast-weight causality.
2. **Mitigating Canonical Order Sensitivity (`K_M11` `0.634 / 0.552 -> >= 0.90`):** Separate why randomized presentation of canonical bases still leaves `55–67%` joint vector errors (`conv3` saddle warmup / support-slot interference / key-addressable memory collision under `81 -> 8` hashing).
3. **Joint Posterior Extension (`chi(q)`):** Explicitly address Gate 12's `w0 + w1 ≡ 0 mod 3` factorization boundary on rank-deficient supports in parallel with arbitrary-basis solver design.
