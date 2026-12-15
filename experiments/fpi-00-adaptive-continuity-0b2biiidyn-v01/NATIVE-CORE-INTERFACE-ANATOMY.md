# Native Core Interface Anatomy (`Gate 02`)

Programmatic PyTorch introspection of `PlasticCTMFastPW64` (`K_M11_s20261204_u300` & `K_M11_s20261205_u300`) verifies the exact ABI linking the `16 x 16` acquired plastic matrix `P` to the frozen core dynamics.

## 1. Complete `P` Read/Write Graph in `CTMBaseW64.infer_step` & `apply_P_delta_update`

- `infer_step` (`T_within = 4` ticks):
  1. `z_t = _normalize_z(tanh(proj_z([x_t(32), h(64), m_q(8)])))` in `R^{16}` (`proj_z: Linear(104, 16)`).
  2. `u_p = P @ z_t` in `R^{16}`.
  3. `h <- gru_obs([x_t(32), m_q(8), u_p(16)], h)` (`gru_obs: GRUCell(56, 64)`).
  4. Output head `out_head([x_t(32), h(64), m_q(8)])` -> `lg_src` (`3` logits). **`out_head` does NOT read `P` or `u_p` directly**; `P` drives step prediction and plasticity exclusively via columns `40:56` of `gru_obs.weight_ih` (`W_{R,P}` in `R^{192 x 16}`).
- `apply_P_delta_update`:
  - `e_post = 2 * tanh(w_e(onehot(y) - p_src))` clipped to norm `E_MAX = 4.0`; `alpha = 0.35 * sigmoid(w_g(...))`.
  - `R = (1 - 0.02) P_before + (alpha / (max(||z||^2, 0.25^2) + 1e-4)) (e_post - (1 - 0.02) P_before z) z^T`.
  - Normalized Frobenius sphere clip: `P_after = R / max(1, ||R||_F / 4.0)`.

## 2. Empirical Spectral Structure of Core Injection Operator `W_{R,P}`

| Seed | `||W_{R,P}||_F` | `||W_ih[x_t(0:32)]||_F` | `||W_ih[m_q(32:40)]||_F` | Reset `0:64` | Update `64:128` | New `128:192` | Rank (`>1e-8`) | Cond `s_0/s_15` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `20261204` | `8.6401` | `14.1292` | `6.1430` | `5.4410` | `5.4743` | `3.8092` | `16` | `6.5761` |
| `20261205` | `8.7580` | `14.2345` | `6.1656` | `5.2036` | `5.4120` | `4.0974` | `16` | `6.4293` |

- **Top-3 Mode Dominance:** `20261204` singular values = `[5.053, 4.992, 3.090, 1.306, ..., 0.768]`; `20261205` = `[5.611, 3.979, 3.360, 1.315, ..., 0.873]`. The top 3 modes carry roughly `25x-43x` higher squared gain in `gru_obs` preactivations than the trailing modes, motivating `W_{R,P}`-projected compilation (`D05`, `D06`) over unweighted `P z` (`D04`).
- Full numeric anatomy archived in [DYNAMICAL-CALIBRATION-POPULATION-LOCK.json](file:///c:/code land/clean-rust/experiments/fpi-00-adaptive-continuity-0b2biiidyn-v01/DYNAMICAL-CALIBRATION-POPULATION-LOCK.json).
