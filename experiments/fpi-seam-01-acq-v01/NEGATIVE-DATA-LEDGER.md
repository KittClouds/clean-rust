# Negative Data & Honest Failure Ledger (`FPI-SEAM-01`)

All negative empirical findings and failed script invocations are preserved verbatim without retry sweeps or post-hoc redefinition.

## 1. Empirical Scientific Negative Findings
1. **Zero Native Acquisition Lift (`H1` / Pilot Core Negative Result):**
   - Across `10` bounded `300`-step neural fits (`F16, F0, J16, J0, Matched_M11` x `2` seeds) trained strictly on exact uniform public-support posterior cross-entropy (zero `Omega_tgt` coefficient labels), **none** lifted above uniform chance (`~1/3` accuracy, `~ln(3) = 1.0986` cross-entropy) on `Fresh_Canon_Full_108` or `Fresh_Coord_G1_108`.
   - Two-seed `Fresh_Canon_Full_108` step-8 accuracy / CLL: `F16` (`0.337963 / 1.100048`), `F0` (`0.334491 / 1.099560`), `J16` (`0.305845 / 1.107675`), `J0` (`0.298611 / 1.110067`), `Matched_M11` (`0.338831 / 1.104162`) vs `Empty_Uniform` (`0.324653 / 1.098612`) and `Exact_GF3_30B` (`1.000000 / 0.000000`).
2. **Cluster Bootstrap Null / Unfavorable Contrasts vs `Empty_Uniform` & `Matched_M11`:**
   - `F16` vs `Empty_Uniform` step-8 CLL gain (`canon`, 27 rule clusters): `-0.002668 [-0.005949, +0.000339]` (`s20261204`) and `-0.000204 [-0.001698, +0.001332]` (`s20261205`).
   - `J16` vs `F16` step-8 acc difference: `-0.031829 [-0.065394, +0.001157]` (`s20261204`) and `-0.032407 [-0.063657, -0.001157]` (`s20261205`), and `J16` worsened CLL vs `F16` by `+0.007572–+0.007681 nats`.
3. **Gate 07 Coupled Posterior Witness (`Coupled_Witness_AB_54`) Null Separation:**
   - Although Gate 01 verified exact mathematical separation (`W3`: `J_p_y0 = 0.999667` vs `F_p_y0 = 0.333333`), trained `J16` failed to acquire correlated Bayesian belief updates (`step4_corr_acc = 0.293982, corr_cll = 1.101020`, trailing `Exact_Joint_Bayes_243` `0.694444 / 0.549306`).
4. **Gate 08 `d`-Causality Inconclusive / Moot Due to Upstream Acquisition Failure (`H2`):**
   - Interventions `2_zero_d_regrow`, `3_zero_d_persistent`, `4_cross_rule_shuffle_d`, and `5_norm_matched_random_d` shifted step-8 output probabilities (`|dP| = 0.024–0.045` for `F16`, `0.003–0.005` for `J16`), proving `d` is dynamically coupled into `U_theta`, **but** native `1_full_native` itself rests at chance (`0.337–0.339` `F16`, `0.305–0.307` `J16`), so no positive `d`-mediated continuation benefit can be claimed.
5. **Verified Structural & Optimization Root Causes (`SEAM-01` Diagnosis):**
   - `F16` and `Matched_M11` sit in a 5-factor `conv3` uniform-factor zero-Jacobian saddle at init (`F16_init total_grad_norm = 0.00088277`, `Matched_M11_init = 0.00051766`). Without `0b2bicm`'s auxiliary hidden-coefficient loss (`Omega_tgt`), 300 steps are insufficient to break out reliably (`Matched_M11_s20261205` just reached `outer_post_ce = 1.089316` at step 300).
   - `J16_init` avoids the `conv3` saddle (`total_grad_norm = 0.01483492`, ~`16.8x` larger), yet blind 242-dim residual regression across steps `1..8` pushed `||e||_2` to `12.1877` at step 8 while raising CLL above `ln(3)`.
6. **Historical `Hist_K_M11` Arbitrary-Support Boundary Re-Confirmed:**
   - `Hist_K_M11_s20261204` (`0.634259` on canonical-basis `tune_K`) remains at `0.337095` on arbitrary rank-5 `Fresh_Canon_Full_108`.

## 2. Failed Script Attempts Billed Honest Accounting (6 of 11 Attempts)
- Attempt #2 (`Gates02_06_PopLock_Census_Preflight`, `1.9688 CPU-s`): failed assertion on `rank=1, k_supp=8` (`GF(3)^4` rank-1 affine subspace has `<= 1` distinct affine point). Fixed `k_s = min(8, 3**(r-1))`.
- Attempt #3 (`Gates02_06_PopLock_Census_Preflight`, `4.1406 CPU-s`): failed `einsum` operand dimension mismatch in `encode_x_onehot12` (batch passed 32-dim float vector `tp["X_K"]` instead of `[N, 8, 4]` int tuples).
- Attempt #4 (`Gates02_06_PopLock_Census_Preflight`, `8.5625 CPU-s`): failed attribute error accessing `PlasticCTMFastPW64.init_state` in `forward_m11_multi_boundary`.
- Attempt #8 (`Gate17_Independent_Verifier`, `0.1406 CPU-s`): `KeyError: 'DEV_CONFIRM_0B2B'` because `load_permitted_rule_splits()` intentionally omits `DEV_CONFIRM` rules and exposes `confirm_rules_unmaterialized_count: 54`.
- Attempt #9 (`Gate17_Independent_Verifier`, `0.1406 CPU-s`): `IndexError` mixing `16`-query `pop_canon` and `8`-query `pop_coupled` in a single batch helper call.
- Attempt #10 (`Gate17_Independent_Verifier`, `0.1719 CPU-s`): `KeyError: 'fit_records'` vs `"fits"` schema key in `TRAINING-PREFLIGHT-AND-FIT-LEDGER.json`.
