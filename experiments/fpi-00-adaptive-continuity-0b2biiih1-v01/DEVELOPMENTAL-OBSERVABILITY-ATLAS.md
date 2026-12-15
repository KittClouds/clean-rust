# Developmental Observability Atlas (`Gate 03`)

**Receipts JSON:** [`NULLSPACE-TRANSITION-VERIFICATION-RECEIPTS.json`](file:///c:/code%20land/clean-rust/experiments/fpi-00-adaptive-continuity-0b2biiih1-v01/NULLSPACE-TRANSITION-VERIFICATION-RECEIPTS.json)

Grounded in linear realization theory (Kalman 1963) extended to switched linear transition sequences (Petreczky, Bako & van Schuppen 2013) and predictive state sufficiency (Littman, Sutton & Singh 2001), we evaluate finite-horizon observability $\mathcal{O}_H = [A; A F_1; \dots; A F_H\cdots F_1]$ ($F_t = I_{16}\otimes R_t^\top$ verified in C row-major order) across $H \in \{0,1,2,3,4\}$ strictly on authorized `Pop A ALIGN_FIT` `TRAIN` trajectories (`16` episodes per seed).

## 1. Single-Trajectory Observability (`H0..H4`, `tol=1e-8`)

| Horizon | Max Bound | `20261204` Rank (`1e-4 / 1e-8 / 1e-12`) | `20261204` Null Dims Exposed / Energy | `20261205` Rank (`1e-4 / 1e-8 / 1e-12`) | `20261205` Null Dims Exposed / Energy |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `H0` | `10` | `10.0 / 10.0 / 10.0` | `0.0` (`0.407244`) | `10.0 / 10.0 / 10.0` | `0.0` (`0.364034`) |
| `H1` | `20` | `20.0 / 20.0 / 20.0` | `10.0` (`0.605746`) | `20.0 / 20.0 / 20.0` | `10.0` (`0.606833`) |
| `H2` | `30` | `30.0 / 30.0 / 30.0` | `20.0` (`0.724974`) | `29.88 / 30.0 / 30.0` | `20.0` (`0.717596`) |
| `H3` | `40` | `39.94 / 40.0 / 40.0` | `30.0` (`0.799210`) | `39.19 / 40.0 / 40.0` | `30.0` (`0.796946`) |
| **`H4`** | **`50`** | **`49.31 / 50.0 / 50.0`** | **`40.0` (`0.854407`)** | **`48.19 / 50.0 / 50.0`** | **`40.0` (`0.839151`)** |

## 2. Numerical Rank vs Effective Singular Influence (Multi-Trajectory `O_stacked`)

Over `16` stacked `TRAIN` trajectories (`800 x 256`), direct FP64 SVD yields:
- **Full `O_stacked_H4`:** Numerical rank = **`256 / 256`** at `1e-8` & `1e-12` (`203 / 256` on `04`, `196 / 256` on `05` at `1e-4`), **yet effective rank $\text{eff\_rank} = (\sum \sigma)^2 / \sum \sigma^2 = 10.6941$ (`04`) and $10.6276$ (`05`)** (`top5_sv = 64.83..36.31` vs `min_sv = 0.00122 / 0.00093`).
- **Newly Observable Nullspace `O_stacked N_A`:** Exact rank **`246 / 246`** across all three tolerances (`1e-4`, `1e-8`, `1e-12`) with **`eff_rank = 25.59` (`04`) and `29.11` (`05`)**.
- Forced-transition prediction parity holds to **`1.44e-15`** (`04`) and **`1.33e-15`** (`05`).
