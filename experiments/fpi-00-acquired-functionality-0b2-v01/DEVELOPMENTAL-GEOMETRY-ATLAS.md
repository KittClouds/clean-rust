# Stage 0B.2A · Developmental Geometry, Contraction & Span Audit Atlas (Gate 05)

- **Campaign:** `fpi-00-acquired-functionality-0b2-v01` (`0B.2A_FROZEN_TRANSFER`)
- **Models Audited:** All `4` untouched frozen `PlasticCTM_FastP_T4` checkpoints (`W64` & `W32`, seeds `20261204` & `20261205`) across all `3,024` fresh transfer worlds (`193,536` `P_t` updates per checkpoint).
- **Contraction & Numerical Safety:** **Zero skipped updates (`skipped = 0 / 193,536`)**, **zero `P_t` NaN/zero-block collapses (`zero_p_blocks_end = 0`)**, and max spectral contraction residual across all `3,024` worlds **`<= 9.5e-7`**.

---

## 1. Per-Checkpoint Geometry & Clipping Summary (`ALL` `3,024` Worlds)

| Checkpoint | Updates (`Clip Hits / Rate`) | `eff_rank_1` (`± std`) | `eff_rank_2` (`± std`) | `top1_E` (`top3_E`) | `||P||_2` / `||P||_F` (End Mean) | `||ΔP||_F` / `cos(y, P z)` | `Mean Top-6 Singular Values (s_1..s_6)` |
|---|---|---|---|---|---|---|---|
| **`PlasticCTM_W64_s20261204`** | `193,536` (`220` / `0.001137`) | `2.7461 ± 0.5253` | `1.8908 ± 0.4833` | `0.76202` (`0.99934`) | `2.2316` / `2.0784` | `0.5967` / `0.06089` | `[2.23155, 1.06513, 0.51597, 0.05015, 0.02390, 0.01170]` |
| **`PlasticCTM_W64_s20261205`** | `193,536` (`3` / `0.000016`) | `2.6823 ± 0.5534` | `1.7932 ± 0.4877` | `0.79422` (`0.99933`) | `2.2241` / `1.9519` | `0.5419` / `0.07121` | `[2.22405, 0.95217, 0.47279, 0.04746, 0.02347, 0.01152]` |
| **`PlasticCTM_W32_s20261204`** | `193,536` (`781` / `0.004035`) | `2.7417 ± 0.5250` | `1.8132 ± 0.4665` | `0.78796` (`0.99920`) | `2.5999` / `2.2776` | `0.6246` / `0.06702` | `[2.59987, 1.16318, 0.56152, 0.06276, 0.03128, 0.01510]` |
| **`PlasticCTM_W32_s20261205`** | `193,536` (`666` / `0.003441`) | `2.8949 ± 0.4573` | `2.0266 ± 0.4466` | `0.71881` (`0.99921`) | `2.1997` / `2.1642` | `0.5833` / `0.07989` | `[2.19971, 1.21732, 0.59376, 0.05802, 0.02899, 0.01465]` |

---

## 2. Per-Axis Spectral Structure (`er1` / `er2` / `top3_E` / `||ΔP||_F` / `clip_rate`)

| Axis | `W64_s20261204` | `W64_s20261205` | `W32_s20261204` | `W32_s20261205` |
|---|---|---|---|---|
| **`A0_LEX_ONLY`** | `2.6305` / `1.8061` / `0.99951` / `0.5770` (`0.000318`) | `2.5505` / `1.6905` / `0.99953` / `0.5292` (`0.000000`) | `2.6175` / `1.7172` / `0.99939` / `0.6083` (`0.001071`) | `2.7839` / `1.9445` / `0.99939` / `0.5540` (`0.001013`) |
| **`A1_GRAPH_STRUCT`** | `2.9803` / `2.0918` / `0.99902` / `0.6438` (`0.002980`) | `2.9332` / `2.0074` / `0.99896` / `0.5791` (`0.000058`) | `3.0003` / `2.0339` / `0.99881` / `0.6685` (`0.006568`) | `3.1125` / `2.2310` / `0.99890` / `0.6445` (`0.007089`) |
| **`A2_EXPERIENCE_DIST`** | `2.6583` / `1.7817` / `0.99942` / `0.5785` (`0.001218`) | `2.5749` / `1.6746` / `0.99945` / `0.5262` (`0.000015`) | `2.6427` / `1.7050` / `0.99933` / `0.6091` (`0.006579`) | `2.8195` / `1.9188` / `0.99933` / `0.5616` (`0.003960`) |
| **`A3_SCHED_FACTOR`** | `2.9911` / `2.1281` / `0.99907` / `0.6305` (`0.000951`) | `2.9786` / `2.0669` / `0.99898` / `0.5708` (`0.000000`) | `2.9739` / `2.0372` / `0.99887` / `0.6466` (`0.001943`) | `3.1054` / `2.2339` / `0.99886` / `0.6343` (`0.004630`) |
| **`A4_CORR_FACTOR`** | `2.5755` / `1.7600` / `0.99956` / `0.5803` (`0.000087`) | `2.5018` / `1.6544` / `0.99957` / `0.5267` (`0.000000`) | `2.5819` / `1.6826` / `0.99945` / `0.6110` (`0.001100`) | `2.7433` / `1.9108` / `0.99945` / `0.5567` (`0.000405`) |

> **Geometry Finding (`A1` & `A3` Expansion vs Low-Rank Energy):** Under unfamiliar stochastic/non-stationary graphs (`A1`) and delayed schedules (`A3`), `eff_rank_1` expands cleanly from `~2.55–2.63` (`A0`) to **`2.93–3.11`**, `||ΔP||_F` increases, and clip rates stay `< 0.71%` (`<= 0.007089`) while top-`3` singular energy remains `0.99881–0.99957`. That proves **no dimensional explosion or rank collapse**: the frozen delta rule still operates cleanly inside a `3`-mode dominant subspace (plus structured tail modes audited below).

---

## 3. Section 11.2 / SBP-11 Algebraic Span & Gram Rank Audit (`PlasticCTM_W64_s20261204`)

Reconciling Scientist 1's Section 11.2 span invariant on `P_T in span(E_1..T) x span(Z_1..T)` (`4` representative trajectories, `2` context blocks each = `8` independent block audits):

| Representative World (`blk`) | `n_updates` | `rank(Z)` | `rank(E)` | `rank(P)` | `rank(P) <= min(rank(E), rank(Z))` | Out-of-Col-Span Rel Err | Out-of-Row-Span Rel Err | Top-4 `P` Singular Values |
|---|---|---|---|---|---|---|---|---|
| `w0` `A0_STABLE` (`blk 0`) | `30` | `16` | `8` | `6` | **`True`** | `8.26e-16` | `1.35e-15` | `[2.22376, 0.20797, 0.07517, 0.00197]` |
| `w0` `A0_STABLE` (`blk 1`) | `34` | `16` | `8` | `6` | **`True`** | `1.42e-15` | `5.79e-16` | `[2.57955, 0.26325, 0.06559, 0.00140]` |
| `w18` `A0_CYCLIC` (`blk 0`) | `28` | `16` | `14` | `12` | **`True`** | `5.31e-16` | `9.98e-16` | `[1.92451, 1.31980, 1.07273, 0.04984]` |
| `w18` `A0_CYCLIC` (`blk 1`) | `36` | `16` | `13` | `11` | **`True`** | `7.77e-16` | `1.14e-15` | `[2.35388, 0.71764, 0.54471, 0.03108]` |
| `w60` `A1_STOCH_3STATE` (`blk 0`) | `33` | `16` | `14` | `11` | **`True`** | `4.53e-16` | `1.40e-15` | `[1.74011, 0.99247, 0.43355, 0.07539]` |
| `w60` `A1_STOCH_3STATE` (`blk 1`) | `31` | `16` | `14` | `11` | **`True`** | `4.87e-16` | `7.14e-16` | `[2.23685, 0.82544, 0.50014, 0.05368]` |
| `w96` `A2_SPARSE_25` (`blk 0`) | `32` | `16` | `12` | `10` | **`True`** | `7.74e-16` | `1.29e-15` | `[1.69280, 0.81692, 0.29353, 0.04017]` |
| `w96` `A2_SPARSE_25` (`blk 1`) | `32` | `16` | `11` | `9` | **`True`** | `3.89e-16` | `1.38e-15` | `[2.11938, 0.57332, 0.47328, 0.02263]` |

**Algebraic Verification:**
- Every single block (`8/8`) holds exact membership in `span(E) x span(Z)` down to floating-point machine epsilon (`<= 1.42e-15`).
- Why does `rank(P)` reach `9..12` on cyclic, stochastic, and sparse trajectories even with `3` public candidate values? Because the fast-weight write error `e_t = target_p_proj(d_v) - P_prev z_t` (`E` rank `11..14`) injects nonlinear neural error-projection modes into `P_t`, while the top `3` singular values absorb `>= 99.88%` of Frobenius energy (`s_4 <= 0.075`). This explains both low effective rank (`~2.7–3.1`) and non-3 exact algebraic rank in full precision.
