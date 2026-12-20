# Stage 0B.2 Controlled Transformation Transplantation Protocol (`DESIGN_ONLY`)

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01`
- **Authorization:** `DESIGN_ONLY` (`execution_authorized: false`, `Qualification: HOLD`)
- **Machine Spec:** [CONTROLLED-TRANSPLANT-SPEC.json](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquired-functionality-0b2-v01/CONTROLLED-TRANSPLANT-SPEC.json)

> [!IMPORTANT]
> Transformation transplantation (`P_donor -> recipient`) is strictly a **controlled experimental diagnostic** to test whether fast weights encode an abstract, coordinate-compatible computational operation. It grants **zero** autonomous deployment authority, cross-agent self-modification privilege, or production promotion.

---

## 1. Donor / Recipient Pair Construction & Compatibility Locks

1. **Checkpoint Gauge Identity Lock:** Every `(donor, recipient)` pair must use the **exact same frozen checkpoint** (`ckpt_sha256_donor == ckpt_sha256_recipient`, identical width `W64` or `W32`, identical seed `20261204` or `20261205`). Cross-seed and cross-width `P` transplants are explicitly forbidden because `proj_z` (`Linear(W+40, 16)`) and `gru_obs` coordinate gauges differ across training trajectories.
2. **Disjoint Support & Surface Identities:** Donor world `W_donor` and recipient world `W_recip` sample **disjoint lexical vocabularies and disjoint entity identities** (`E_donor intersect E_recip = empty`) so no token/slot overlap can masquerade as rule transfer.
3. **Zero Hidden Compatibility Leaks:** Neither the public stream `obs_text`/`qry_text` nor metadata exposes whether `omega_donor == omega_recip` to the model. Only the offline evaluator reads `omega_donor` and `omega_recip` to stratify matched vs incompatible contrasts.
4. **Strict Freeze During Query Scoring:** Once `P_donor` (size `2x16x16 = 512` `float32` = `2,048` bytes) is installed into the recipient prior to the query phase, **all `Delta P` updates and `lambda_P` decays are disabled (`freeze_P_during_query = true`)** and feedback is withheld throughout the query horizon so query accuracy reflects *only* the transplanted transformation (never re-adaptation on query feedback).

---

## 2. Six Matched Interventions (`T0`..`T5`)

For every `(world_pair, seed, k_supp)` evaluate:
1. **`T0_NATIVE_RECIPIENT`:** Recipient runs its own support experience `k_supp` then predicts frozen queries natively.
2. **`T1_ZERO_P_RECIPIENT`:** Identical recipient with `P_t = 0` (`CI-01`, no plasticity).
3. **`T2_COMPAT_DONOR_P`:** Donor runs `k_supp` support steps under a **matched latent rule** (`omega_donor == omega_recip`) on disjoint donor entities; install `P_donor` into recipient.
4. **`T3_INCOMPAT_DONOR_P`:** Donor runs identical `k_supp` support steps under an **incompatible latent rule** (`omega_donor != omega_recip`, e.g., negated/permuted/distinct family rule); install `P_donor` into recipient.
5. **`T4_NORM_SPECTRUM_SHAM_P`:** Replace each `16x16` block of `P_compat` with $U_{\text{rand}} \Sigma(P_{\text{compat}}) V_{\text{rand}}^T$ using independent random Haar-orthogonal matrices $U_{\text{rand}}, V_{\text{rand}} \in O(16)$, verifying exact Frobenius norm, spectral norm, and full `16`-value singular spectrum match within $\le 10^{-6}$ while destroying directional alignment with `proj_z`/`gru_obs`.
6. **`T5_MATCHED_M_TRANSFER`:** Transfer donor's slow associative memory `M_donor` (`96` floats) rather than `P_donor` (paired with `recipient zero-P` and `recipient native-P` sub-arms) under matched experience cost to prove fast-weight transfer vs ordinary key-slot transfer.

---

## 3. Factorial Content-State & Trace Isolation (`C0`..`C3`)

To prevent donor/recipient content state (`M`), recurrent hidden state (`h`), or delayed feedback queues from confounding what `P_donor` actually carries:
- **`C0_RETAIN_RECIPIENT_CONTENT`:** Recipient retains its own pre-query `(M_recip, h_recip, trace)` (evaluating `P` swap inside an already primed recipient).
- **`C1_RESET_M_ONLY`:** Zero recipient associative memory `M_recip = 0` (`h_recip` retained).
- **`C2_RESET_H_AND_TRACE_ONLY`:** Zero recipient recurrent state `h_recip = 0` and feedback trace buffers (`M_recip` retained).
- **`C3_FACTORIAL_FULL_CONTENT_RESET`:** Zero **all** non-`P` recipient dynamic state (`M_recip = 0`, `h_recip = 0`, `feedback_trace = 0`), leaving **only** frozen `theta` + transplanted `P_donor` to compute query outputs (optionally preceded only by minimal `1`-step query read framing cleanly shared across `T1`..`T4`).

---

## 4. Required Causal Contrast Structure & Equal-Experience Billing

1. **Primary Transfer Effect:** `T2_COMPAT_DONOR_P - T3_INCOMPAT_DONOR_P` (and `T2_COMPAT_DONOR_P - T4_NORM_SPECTRUM_SHAM_P`) under **`C3_FACTORIAL_FULL_CONTENT_RESET`** and zero-support recipient! Positive delta in BOTH seeds across `12` clusters proves transferred `P` encodes *rule-specific* computational transformation rather than generic preconditioning, spectral magnitude, or recipient memory.
2. **Comparison Against Equal-Experience Baseline:** Always display `(T2_COMPAT_DONOR_P)` alongside `(T0_NATIVE_RECIPIENT at same k_supp)` AND **`k_donor + k_recip` total experience equalized controls** — explicitly billing donor support execution CPU (`wall_s`, `cpu_s`) and `2,048`-byte `P` state transfer overhead in the resource ledger.
