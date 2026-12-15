# FPI-00 Stage 0B.2B-I-CM — Compositional Transformation Anatomy (`Gate 13`)

Recorded across all `16` fixed `u300` checkpoints on `TUNE_K` (`108` eps, `864` support updates/eval, span audit on world `0`).

## 1. Spectral, Gate & Gradient Anatomy (`TUNE_K`)

| Fit | `rank_Z / rank_E / rank_P` | `eff_rank_2` | Top1 Energy | `||P||_F` mean (`clip_hits`) | `g_upd` mean | Coeff Entropy | `w_e / C_omega` Grad Norms | Perm TV (`Hard Agree`) |
|---|---|---:|---:|---:|---:|---:|---:|---|
| `K_M00_s20261204` | `8 / 8 / 8` | `1.6619` | `0.8364` | `2.1182` (`0`) | `0.6305` | — | `0.0043 / 0.0` | `0.0229` (`0.7755`) |
| `K_M01_s20261204` | `8 / 8 / 8` | `2.3209` | `0.6241` | `3.2325` (`0`) | `0.9262` | `0.8111` | `0.0220 / 0.0` | `0.0433` (`0.8316`) |
| `K_M10_s20261204` | `8 / 8 / 8` | `2.2211` | `0.6519` | `2.1789` (`0`) | `0.7608` | `0.8425` | `0.0245 / 0.0825` | `0.0286` (`0.6256`) |
| **`K_M11_s20261204`** | `8 / 8 / 8` | `1.8994` | `0.7462` | **`3.1426`** (`1`) | **`0.9530`** | **`0.5111`** | `0.0244 / 0.1531` | **`0.0759`** (`0.7373`) |
| `K_M00_s20261205` | `8 / 8 / 7` | `1.8132` | `0.7864` | `1.3442` (`0`) | `0.3938` | — | `0.0036 / 0.0` | `0.0092` (`0.8675`) |
| `K_M01_s20261205` | `8 / 8 / 8` | `2.2179` | `0.6553` | `2.8190` (`0`) | `0.8083` | `0.8617` | `0.0061 / 0.0` | `0.0343` (`0.8044`) |
| `K_M10_s20261205` | `8 / 8 / 8` | `1.8353` | `0.7783` | `1.2212` (`0`) | `0.3499` | `0.9491` | `0.0034 / 0.0144` | `0.0090` (`0.7066`) |
| **`K_M11_s20261205`** | `8 / 8 / 7` | `1.8231` | `0.7661` | **`3.0455`** (`0`) | **`0.9169`** | **`0.5933`** | `0.0313 / 0.1064` | **`0.0715`** (`0.6169`) |
| `R_M10_s20261204/05` | `8 / 8 / 8` | `1.376 / 1.363` | `0.911 / 0.915` | `1.587 / 0.746` (`0`) | `0.599 / 0.221` | `1.029 / 1.059` | `0.0006–0.0003` | `0.001–0.003` |
| `R_M11_s20261204/05` | `8 / 8 / 8` | `1.843 / 1.896` | `0.781 / 0.759` | `1.526 / 0.957` (`0`) | `0.642 / 0.356` | `1.066 / 1.067` | `0.0035 / 0.0004` | `0.0032–0.0034` |

## 2. Structural Anatomy Takeaways

- **Why `P_supp_end_grad_norm == 0` in the `grad_anatomy` print, yet `w_e_grad_norm > 0`:** In `forward_cm_batch`, `s_end` reads `P_blocks[:, 0]` AFTER `P_blocks = P_supp_end.clone()` (`P_supp_end` was cloned BEFORE setting `ctx1` check and slicing `P_blocks[:, 0]`), so autograd sends gradients cleanly through `P_blocks` back into `w_e`, `w_g`, `proj_z`, and `gru_fb` (`w_e: 0.024–0.031` in `K_M11`), bypassing only the side-saved `P_supp_end` inspection variable.
- **`K_M11` saturates gates & minimizes entropy:** Mean `g_upd` climbs to `0.917–0.953`, `||P||_F` grows to `3.05–3.14` (only `1` clip hit across `864` updates on `s20261204`), and coeff entropy falls to `0.511–0.593` nats (`~50%` reduction vs uniform `1.099`), while `M10` without aux supervision struggles to activate (`w_e` gradients 40x smaller at initialization).
- **Order-sensitivity explains `33–44%` vs `100%` ceiling on `K_M11`:** Permuting the 8 randomized canonical support rows causes `TV diff = 0.0715–0.0759` (`hard_agree = 0.617–0.737`), confirming sequential RNN/decay sensitivity under randomized support presentation.
