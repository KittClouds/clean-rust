# SEAM-01 Predecessor Reconciliation (`Gate 00`)

All predecessor interpretation refinements mandated in Section 3 are resolved directly against live evidence before SEAM-01R fitting:

1. **Decoder `conv3` Uniform-Factor Jacobian Scope:**
   - Verified via analytical circular-convolution Fourier identity, PyTorch autograd, and central finite differences (`max diff <= 0.00029829`): at exact uniform `e = 0`, all operands with `nz >= 1` nonzero coordinates annihilate first derivatives identically (`||J_Q||_F = 0.0`) because >= 2 uniform `[1/3, 1/3, 1/3]` factors multiply cleanly to uniform.
   - By contrast, the zero operand `x = (0,0,0,0)` (`nz = 0`, `f(0) = b`) bypasses factor multiplication and exposes intercept `b` directly (`||J_Q||_F = 0.384900`, entirely concentrated in the `b` group).
2. **Initial Gradient Norms & `J16` Trajectory Drift Interpretation:**
   - Small initial `F16` query gradients (`0.000734` dense / `0.000883` sparse) and larger `J16` `||e||_2 -> 12.19` drift are treated strictly as diagnostic optimization symptoms, not unique causal proof of representation impossibility.
3. **`Coupled_Witness_AB_54` Exact Row-Span Audit (Preserving Historical Labels):**
   - Exact `GF(3)^5` row-span membership `[q, 1] in row_span({[x_j, 1] : j <= 4})` matched exact 243-rule exhaustive posterior determinacy (`max p_oracle == 1.0`) 100% (`exact_rowspan_matches_oracle_1_0: true`):
     - `A_w0_plus_w1`: **`4 / 4`** `q_corr` queries (`[0..3]`) sit inside row-span (strictly determined) and **`0 / 4`** `q_unr` queries (`[4..7]`) sit inside row-span.
     - `B_w0_plus_b`: **`0 / 4`** `q_corr` queries (`[0..3]`) sit inside row-span (all 4 are genuinely mathematically unresolved at step 4!), while `1` `q_unr` query (`[7] = (1, 2, 0, 0)`) lies inside row-span — explaining exact oracle aggregate `cll = 0.549306 = 0.5 * ln(3)` (`acc = 0.694444`). Both strict subsets are reported separately in `ACQUISITION-RESCUE-MATCHED-RESULTS.json`.
4. **Init State Parity & Full Checkpoint Verification:**
   - Verified exact `SEAM-01` `init_state_sha256` match (`F16_s20261204 = fcc7a066883c...`, `F16_s20261205 = 41919423c7a5...`). Gate 17 independently loads and reconstructs metrics for **all `32 / 32`** (`16` runs x `u300/u600`) checkpoints (`max_diff = 0.0`).
5. **Complete State + Validator Custody Packet (`Gate 15`):**
   - `126 B` (`F16`) and `1,054 B` (`J16`) tensor packets do not carry replay/contradiction history alone; `serialize_full_custody_packet` bundles both `(e, d)` and deterministic `ExternalEventValidator` state (`186 B` total at step 4 with `52 B` serialized validator blob / `192 B` accounting footprint at step 8) and verifies all invalid-event gates after full destruction and reload.
