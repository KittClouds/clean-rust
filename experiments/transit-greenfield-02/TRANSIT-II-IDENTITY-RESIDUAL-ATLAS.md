# TRANSIT · GREENFIELD II · Identity-Residual Operator Atlas

Evaluated centered identity-residual transport `f_r(x) = x + b_r + U_r(K_r - I)V_r^T(x - mu_in)` across rank sweeps (`4..64`, capped at `N_tr = 32` effective modes on `E1`), centering ablations, and contraction contracts (`gemma` 2-hop disjoint `frozen_stratified`).

## 1. Contractive Shared Basis vs Bi-Subspace & Isometry (`rank = 16`)

| Mode | Hop ||M||_op | M3 (k=1) Hit@1 | M4 (DEV kappa) Hit@1 | M5 Single-Vec Hit@1 |
| --- | --- | --- | --- | --- |
| mode_orthogonal_shared | [1.0, 1.0] | 1.000 | 1.000 | 1.000 |
| mode_contractive_shared | [1.0, 1.0] | 0.438 | 0.750 | 1.000 |
| mode_unconstrained_shared | [1.0, 1.0] | 0.438 | 0.750 | 1.000 |
| mode_uncentered_shared | [1.0, 1.0] | 0.500 | 0.500 | 1.000 |
| mode_bi_subspace | [2.188, 2.072] | 0.625 | 0.625 | 1.000 |
| mode_bi_isometry | [1.0, 1.0] | 0.000 | 0.000 | 1.000 |

**Key Findings:**
- **`orthogonal_shared` (`K_r in O(16)`) hits `1.000` on BOTH `M3` and `M4`** while enforcing exact `||M_r||_op = 1.000`, outperforming contractive singular-value clipping (`0.438`/`0.750`), which slightly attenuates role signal inside `span(V)`.
- **Bi-subspace (`U != V`)** violates linear contraction even with clipped `K_r` (`||M||_op = 2.188 / 2.072`), while global ambient Procrustes alignment **`bi_isometry` (`R_0` over 768D)** corrupts the entity complement (`Hit@1 = 0.000`), directly validating **Improvement #2**.

## 2. Rank Sweep (`contractive_shared`)

| Rank Ablation | M3 Hit@1 | M4 Hit@1 | M5 Hit@1 |
| --- | --- | --- | --- |
| rank_4_contractive | 0.312 | 0.500 | 1.000 |
| rank_8_contractive | 0.375 | 0.500 | 1.000 |
| rank_16_contractive | 0.438 | 0.750 | 1.000 |
| rank_32_contractive | 0.500 | 0.500 | 1.000 |
| rank_64_contractive | 0.500 | 0.500 | 1.000 |
