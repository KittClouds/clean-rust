# Decoder & Gradient Anatomy (`FPI-SEAM-01R`, `Gates 02 & 08 TRAIN-Only`)

- **Finite-Difference Verification:** Autograd vs central finite difference (`h=1e-4`) max error `<= 0.00029829` across all operand supports (`0..4` nonzero coords).
- **Uniform `e = 0` Asymmetric Mechanism:** Only `nz = 0` (`x = (0,0,0,0)`) exposes intercept `b` directly (`J_Q` Frobenius norm `> 0`); any `nz >= 1` operand annihilates first derivatives identically (`0.0`) because at least two uniform factors enter `conv3`.

| State Regime | `nz=0` Frob (`b` blk) | `nz=1` Frob | `nz=2` Frob | `nz=3` Frob | `nz=4` Frob |
|---|---:|---:|---:|---:|---:|
| `uniform_e0` | `0.3849 (0.3849)` | `0.0` | `0.0` | `0.0` | `0.0` |
| `small_eps_0.05` | `0.387717 (0.387717)` | `0.008251` | `0.00011` | `1e-06` | `0.0` |
| `after_1_step_init_net` | `0.385355 (0.385355)` | `0.001315` | `3e-06` | `0.0` | `0.0` |

## Initial Network Gradient Norms Across Losses (`batch=36`, `G-A` step 0)
| Arm + Objective | `fc1_grad` | `fc2_grad` | `fc_out_grad` | `total_grad` |
|---|---:|---:|---:|---:|
| `F16_query_only_dense` | `4.5e-05` | `0.000109` | `0.0003` | `0.000734` |
| `F16_state_only_dense` | `0.011658` | `0.027273` | `0.073472` | `0.177849` |
| `F16_combined_P_0.2` | `0.002301` | `0.005377` | `0.014477` | `0.03502` |
| `J16_query_only_dense` | `0.000506` | `0.000297` | `0.003877` | `0.012902` |
| `J16_state_only_dense` | `0.022371` | `0.015233` | `0.155096` | `0.517123` |
| `J16_combined_P_0.2` | `0.004649` | `0.003123` | `0.032349` | `0.107829` |

- **Gate 08 Teacher-Forced Transition (`init J16` at exact step-4 Bayesian state):** Step-4 oracle acc = `0.467014`, after 1 untrained step = `0.596354` (`kl_regret = 0.442606`).
- **Gate 09 Deterministic Additive Joint Baseline (`beta=8.0`, `C_e=186.6762`):** `Fresh_Canon_Full_108` step-8 acc = `1.0` (`cll=0.001013`), `Canon_Basis_TUNE_108` step-8 acc = `1.0`, clip hits = `88`.
