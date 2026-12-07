# Execution–Development Compatibility & Jacobian Atlas (`Gates 13–16`)

This report synthesizes causal hidden-information checks (`Gate 13`), first-event step norms (`Gate 14`), the `729`-fork redundant probe bank (`Gate 15`), and exact analytic `J_ed` Jacobians with central finite-difference verification (`Gate 16`).

## 1. Causal Zero-Lookahead & First-Event Norms (`Gates 13–14`)

- **Gate 13 (Hidden-Information Counterfactual):** Paired `DEV_TUNE` rules `(179, 173)` sharing identical `H_4` prefix events produce **`0.0` bitwise difference** in both `e` and `d` across all shared events, confirming strict causal history dependence with zero hidden target leakage.
- **Gate 14 (First Suffix Event Response):** On `D00_native_res` (novel informative event), `first_de` reaches `7.4379–7.6573` (`F-KP`) and `4.2051–4.7951` (`F-P`), accompanied by `first_dd = 1.4631–1.6217` (`F-KP`) and `2.2438–2.2625` (`F-P`). On `F0-KP`, `first_de` is `6.8189` (`s20261204`) and `7.5051` (`s20261205`) with `first_dd = 0.0`.
- **On `D00_native_red` (redundant event):** Notice `first_de` remains `3.0849–3.5482` on `F0-KP`! Continuous updates inject substantial state energy even on mathematically redundant observations (`Gate 15` below).

## 2. Redundant Probe Bank (`Gate 15`, `n = 729` forks)

Each specimen is evaluated after rank-`4` history (`groups_108`) across redundant extensions comparing executed update (`V_U`) against frozen state (`baseline`):

| Specimen | Forks `n` | Mean `V_U` CLL Gain (`baseline - updated`) | Harmful Fraction (`gain < 0`) | Worst Interference | Best Refinement |
|---|---:|---:|---:|---:|---:|
| `F-KP_s20261204_u600` | `729` | `-0.069011` | `0.610425` (`61.0%`) | `-1.493183` | `+0.482554` |
| `F-P_s20261204_u600` | `729` | `-0.041183` | `0.552812` (`55.3%`) | `-1.063979` | `+0.233765` |
| `F0-KP_s20261204_u600` | `729` | `-0.183113` | `0.718793` (`71.9%`) | `-1.402125` | `+0.488884` |

More than half (`55.3%–71.9%`) of unguarded redundant steps degrade query negative log-likelihood (`F0-KP` worst mean `-0.1831`, `F-KP` worst spike `-1.4932` nat), proving why external gating (`ExternalEventValidator` + norm control) cannot be replaced by the learned continuous map alone.

## 3. Local Compatibility Jacobian `J_ed = \partial e_{t+1} / \partial d_t` (`Gate 16`, `10 x 16`)

| Specimen | State Point | Spectral Norm `\sigma_1` | Frobenius Norm | Effective Rank | Top-3 Singular Values | Central-FD Max Err | `e` Clip Hits |
|---|---|---:|---:|---:|---|---:|---:|
| `F-KP_s20261204` | `rank4_resolving_e3` | `0.685164` | `0.920312` | `7.1223` | `0.6852, 0.3643, 0.3362` | `0.011681` | `0` |
| `F-KP_s20261204` | `rank4_redundant_inspan` | `0.828835` | `1.054316` | `7.3329` | `0.8288, 0.4060, 0.3279` | `0.005351` | `0` |
| `F-KP_s20261204` | `rank5_redundant` | `0.633353` | `0.896308` | `7.5630` | `0.6334, 0.4144, 0.2913` | `0.011933` | `0` |
| `F-P_s20261204` | `rank4_resolving_e3` | `1.480266` | `1.917319` | `6.8976` | `1.4803, 0.9116, 0.5139` | `0.005087` | `0` |
| `F-P_s20261204` | `rank4_redundant_inspan` | `0.909720` | `1.073942` | `5.4930` | `0.9097, 0.4711, 0.2261` | `0.003792` | `0` |
| `F-P_s20261204` | `rank5_redundant` | `0.164163` | `0.209043` | `6.3321` | `0.1642, 0.0850, 0.0798` | `0.002047` | `0` |

Key structural contrast: in `F-KP`, `d` retains nontrivial distributed coupling (`\sigma_1 \approx 0.63–0.83`, `r_eff \approx 7.1–7.6`) across both resolving and redundant transitions, whereas in `F-P` `J_ed` peaks sharply on resolving rank-4 steps (`\sigma_1 = 1.480`) and attenuates strongly by rank-5 redundant (`\sigma_1 = 0.164`).
