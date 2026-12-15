# Acquisition and Preservation Diagnostics (`FPI-SEAM-01`)

## 1. Native Acquisition Results Across Opened `DEV_TUNE` Populations
All 10 newly fitted checkpoints (`F16, F0, J16, J0, Matched_M11` x 2 seeds) completed `300` updates within `283.6407 CPU-s` (`1.098612 = ln(3)` uniform reference). Every model remained near chance accuracy and near `ln(3)` cross-entropy across both arbitrary-rank `Fresh_Canon_Full_108` and `Fresh_Coord_G1_108` (as well as canonical `tune_K` checked diagnostically on `s20261205`):

| Arm | `Canon_Full_108` Step-8 Acc (2-seed) | `Canon_Full_108` Step-8 CLL (2-seed) | `G1_108` Step-8 Acc (2-seed) | `G1_108` Step-8 CLL (2-seed) | Step-8 KL Regret (`Canon`) |
|---|---:|---:|---:|---:|---:|
| `Empty_Uniform` | `0.324653` | `1.098612` | `0.343750` | `1.098612` | `1.098612` |
| `Exact_GF3_30B` / `JointBayes_972B` | `1.000000` | `0.000000` | `1.000000` | `0.000000` | `0.000000` |
| `F16` | `0.337963` | `1.100048` | `0.319734` | `1.099506` | `1.100048` |
| `F0` | `0.334491` | `1.099560` | `0.336516` | `1.098907` | `1.099560` |
| `J16` | `0.305845` | `1.107675` | `0.310474` | `1.106354` | `1.107675` |
| `J0` | `0.298611` | `1.110067` | `0.300926` | `1.108276` | `1.110067` |
| `Matched_M11` | `0.338831` | `1.104162` | `0.331307` | `1.101903` | `1.104162` |
| `Hist_K_M11` | `0.337095` | `1.117573` | `0.335070` | `1.113560` | `1.117573` |

*Diagnostic verification on `0b2bicm`'s canonical `tune_K` (`108` episodes with canonical basis `{0, e1..e4}`):* `Hist_K_M11_s20261204` reaches **`0.634259`** accuracy (it fails on `Fresh_Canon_Full_108` because `_build_fresh_canon_full_108` uses arbitrary rank-5 support), whereas freshly trained `Matched_M11_s20261205` (`0.318866`) and `F16_s20261205` (`0.320602`) also remain at chance on canonical `tune_K`.

## 2. Verified Mechanistic Diagnosis (Observed Gradient & Norm Evidence)
Step-0 gradient audit on batch 0 (`s20261204` schedule) + step `0..8` telemetry directly exposes two concrete causes for zero acquisition lift under the strict `300`-step public-posterior regime:

1. **Five-Factor `conv3` Zero-Jacobian Saddle Point (`F16`, `F0`, and unassisted `Matched_M11`):**
   - At `e_0 = 0`, all five categorical factors in `omega_probs` initialize at `[1/3, 1/3, 1/3]`. Because circular convolution of any zero-sum softmax derivative `delta_p` with `[1/3, 1/3, 1/3]` annihilates identically, the first-order query Jacobian `dQ_F / de|_{e=0}` vanishes (higher-order noise `std=0.02` leaves tiny residual flow).
   - **Measured init gradients (batch 0):** `F16_init total_grad_norm = 0.00088277` (`fc_out_grad = 0.00035916`, `fc1_grad = 5.346e-05`); `Matched_M11_init total_grad_norm = 0.00051766` (`C_omega_grad = 0.00045669`).
   - By contrast, historical `K_M11` in `0b2bicm` bypassed this `conv3` saddle via auxiliary cross-entropy (`loss_aux`) directly supervising `(w0..w3, b)` `omega_logits` from update 1, which `FPI-SEAM-01` excluded to avoid hidden coefficient supervision. `Matched_M11_s20261205` only began escaping the plateau at update `300` (`outer_post_ce = 1.089316`, `train_step8_true_nll = 1.080602`).

2. **High-Dimensional Blind Trajectory Optimization (`J16`, `J0`):**
   - `J16_init` completely avoids the `conv3` saddle: **`total_grad_norm = 0.01483492` (~`16.8x` larger than `F16_init`)**, `fc_out_grad = 0.00445902`, `fc1_grad = 0.00058721`.
   - Yet over 300 updates, `J16` (`s20261204`) drove `||e||_2` outward from `0.0 -> 5.8262 (step 4) -> 12.1877 (step 8)` (`mean_de_raw ~ 1.46–2.12`) without aligning `e` logits to hypothesis log-likelihoods (`acc_step8 = 0.305845`, `cll_step8 = 1.108852`). Asking an uninitialized residual MLP `U_theta` (`78`-wide, `242`-dim output) to discover exact 8-step additive hypothesis log-likelihood increments purely from sparse boundary scalar KL losses at steps `(2, 4, 6, 8)` fails optimization within `300` updates.

## 3. Contract & State-Preservation Wins (`100%` Verified)
While **acquisition failed (`NO_LIFTOFF`)**, every **architectural seam invariant** succeeded cleanly:
- **Zero clipping saturation:** `e_clip_hits = 0` and `d_clip_hits = 0` across all `108` evaluation trajectories.
- **Bitwise query purity (`W1`):** `0.0` probability change under `d`-perturbation (`F16` and `J16`).
- **Bitwise exact state persistence (`Gate 10`):** `0.0` restoration error (`max_e4_restore_abs_err = 0.0`, `max_step8_continuation_prob_diff = 0.0`).
- **Fail-closed event & authority enforcement (`Gate 17`, 10/10):** All corrupt-SHA, truncated-payload, bad-magic, replay `event_seq_id`, `WITHHELD`, `UNTRUSTED`, `CONTRADICTORY`, and label-contradiction inputs rejected deterministically with `0.0` state mutation.
