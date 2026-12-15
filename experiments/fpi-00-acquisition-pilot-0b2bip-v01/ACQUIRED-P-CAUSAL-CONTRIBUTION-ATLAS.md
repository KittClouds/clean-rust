# FPI-00 Stage 0B.2B-I-P — Acquired-`P` Causal Contribution Atlas

Direct counterfactual causal evaluation of `P1_PlasticCTM_FastP_T4_W64` on `DEV_TUNE_0B2B` (`240` episodes, `3,840` queries, best-TUNE epoch `1` checkpoints) comparing:
- **`CI-A` (Native):** Full learned fast weights `P` updated during support and read during queries.
- **`CI-B` (Post-Support Zero-`P`):** Native support rollout followed by exact `P := 0` before query execution (`h` and `M` intact).
- **`CI-C` (Zero-`P` Throughout):** `P := 0` forced at every support and query step.

## 1. Causal Contrast Table (`P1_PlasticCTM_FastP_T4_W64`)

| Seed | Condition | Seq Acc | Seq CLL | Indep-Fork Acc | Indep-Fork CLL | `q0` Mean TV (`CI-A vs CI-B`) | All-Q Mean TV | `q0` Mean KL |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `20261204` | `CI-A` Native | `0.31745` | `1.10558` | `0.31380` | `1.10515` | `—` | `—` | `—` |
| `20261204` | `CI-B` Post-Zero-`P` | `0.32005` | `1.10123` | `0.32292` | `1.10108` | `0.014951` | `0.015456` | `0.000757` |
| `20261204` | `CI-C` Zero-`P` Throughout | `0.31875` | `1.10111` | `0.32266` | `1.10105` | `—` | `—` | `—` |
| `20261205` | `CI-A` Native | `0.32292` | `1.10172` | `0.32474` | `1.10205` | `—` | `—` | `—` |
| `20261205` | `CI-B` Post-Zero-`P` | `0.32500` | `1.10246` | `0.32708` | `1.10295` | `0.005859` | `0.005453` | `0.000113` |
| `20261205` | `CI-C` Zero-`P` Throughout | `0.32760` | `1.10234` | `0.32214` | `1.10280` | `—` | `—` | `—` |

## 2. Rule-Clustered Causal Contrasts (`27` rules)

- **Seed `20261204`:**
  - `CI-A - CI-B` CLL: `+0.004343` (`95% CI: [-0.000085, +0.009344]`), meaning **zeroing `P` reduced TUNE loss (`-0.004343 nat` gain against native `P`)**. `Rank-5` CLL diff: `+0.005791` (`[-0.000029, +0.011711]`).
  - `CI-A - CI-C` CLL: `+0.004461` (`[+0.000134, +0.009443]`).
- **Seed `20261205`:**
  - `CI-A - CI-B` CLL: `-0.000737` (`95% CI: [-0.001167, -0.000288]`), a tiny `+0.000737 nat` calibration nudge (`Rank-5`: `+0.000943`, CI `[+0.000413, +0.001534]`) far below the `>= 0.02 nat` screen (`0.000737 < 0.02`), accompanied by *lower* forced accuracy (`0.32292` native vs `0.32500` `CI-B` and `0.32760` `CI-C`).
  - `CI-A - CI-C` CLL: `-0.000622` (`[-0.001061, -0.000158]`).

## 3. Interpretation

Fast weights `P` are numerically alive (`P` norm `~0.81–2.96`) and causally perturb output distributions (`q0` TV `0.0059–0.0150`), and sequential vs single-query independent forks give consistent behavior (`indep_fork` within `~0.003–0.005` acc). However, acquired `P` does **not** store a functional rule operator in the best-TUNE checkpoints (`passes_p_causal_screen = false` for both seeds).
