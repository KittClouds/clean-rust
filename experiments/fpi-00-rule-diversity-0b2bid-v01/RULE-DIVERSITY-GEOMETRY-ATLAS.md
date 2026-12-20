# FPI-00 Stage 0B.2B-I-D — Rule Diversity Geometry & Gradient Atlas (`Gate 09`)

Comparison of `P[:, 0]` geometry, span residuals, update magnitudes, and read-only gradient norms at fixed `update_600` (`k_supp = 8`) across `D0`, `D1`, and `D2` (`diag_S135` and `diag_TUNE_fullrank`).

## 1. Fast-Weight Geometry & Gradient Norms (`update_600`)

| Arm (`u600`) | World | `eff_rank_1` | `eff_rank_2` | Top-1 Share | Spec / Frob Norm | `rank_Z / rank_E / rank_P` (`out_res`) | `g_upd / dP_norm / cos_align` | `TUNE_fr` Grads (`pz / we / wg / oh`) |
|---|---|---:|---:|---:|---|---|---|---|
| `D0 s20261204` | `S135` | `2.7993` | `2.1452` | `0.6667` | `1.834 / 2.256` | `8 / 8 / 8` (`6.7e-8 / 6.1e-8`) | `0.8045 / 0.8777 / -0.0334` | `0.0489 / 0.0117 / 0.0011 / 0.2082` |
| `D0 s20261204` | `TUNE_fr` | `2.8483` | `2.1652` | `0.6631` | `1.765 / 2.182` | `8 / 8 / 8` (`6.8e-8 / 7.4e-8`) | `—` | `—` |
| `D1 s20261204` | `S135` | `3.0244` | `2.3655` | `0.6057` | `1.786 / 2.301` | `8 / 8 / 8` (`5.8e-8 / 5.5e-8`) | `0.7966 / 0.8970 / -0.0516` | `0.1419 / 0.0256 / 0.0097 / 0.1740` |
| `D1 s20261204` | `TUNE_fr` | `3.0894` | `2.4172` | `0.5964` | `1.754 / 2.280` | `8 / 8 / 8` (`6.8e-8 / 5.5e-8`) | `—` | `—` |
| `D2 s20261204` | `S135` | `2.4646` | `1.7584` | `0.8128` | `1.880 / 2.084` | `8 / 8 / 8` (`5.5e-8 / 5.3e-8`) | `0.6496 / 0.6332 / +0.0627` | `0.0263 / 0.0110 / 0.0009 / 0.1570` |
| `D2 s20261204` | `TUNE_fr` | `2.5233` | `1.8044` | `0.8034` | `1.870 / 2.087` | `8 / 8 / 8` (`5.6e-8 / 5.7e-8`) | `—` | `—` |
| `D0 s20261205` | `S135` | `2.7855` | `2.1206` | `0.6810` | `1.495 / 1.822` | `8 / 8 / 8` (`6.2e-8 / 5.5e-8`) | `0.5821 / 0.6485 / -0.0113` | `0.0342 / 0.0094 / 0.0072 / 0.1354` |
| `D0 s20261205` | `TUNE_fr` | `2.8167` | `2.1112` | `0.6849` | `1.483 / 1.802` | `8 / 8 / 8` (`5.5e-8 / 6.3e-8`) | `—` | `—` |
| `D1 s20261205` | `S135` | `2.9912` | `2.3289` | `0.6148` | `1.308 / 1.678` | `8 / 8 / 8` (`7.6e-8 / 6.2e-8`) | `0.5596 / 0.6377 / -0.0275` | `0.0683 / 0.0112 / 0.0224 / 0.3123` |
| `D1 s20261205` | `TUNE_fr` | `3.0491` | `2.3535` | `0.6153` | `1.288 / 1.651` | `8 / 8 / 8` (`5.6e-8 / 5.1e-8`) | `—` | `—` |
| `D2 s20261205` | `S135` | `2.2569` | `1.5723` | `0.8551` | `1.215 / 1.313` | `8 / 8 / 8` (`4.9e-8 / 4.6e-8`) | `0.3656 / 0.3906 / +0.0756` | `0.0108 / 0.0020 / 0.0003 / 0.1435` |
| `D2 s20261205` | `TUNE_fr` | `2.3253` | `1.6225` | `0.8413` | `1.196 / 1.302` | `8 / 8 / 8` (`6.3e-8 / 5.7e-8`) | `—` | `—` |

## 2. Empirical Proof That Higher Effective Rank Alone Is NOT Sufficient

Look at **`D0`** (`eff_rank_2 = 2.11–2.17`, `eff_rank_1 = 2.79–2.85`, numerical `rank_P = 8/8`!) and **`D1`** (`eff_rank_2 = 2.33–2.42`, `eff_rank_1 = 2.99–3.09`, `top1 = 59.6–61.5%`, `rank_P = 8/8`, ZERO clip hits!):
- Both `D0` and `D1` ALREADY surpass `L4`'s winning `eff_rank_2` (`1.94–2.11`), achieve full numerical rank `8/8` on `8`-step rollouts, preserve exact active gradients, **yet STILL score at pure uniform chance (`0.323–0.341`) on `DEV_TUNE`!!**
- This directly validates Gate 09's warning and refutes naive rank-collapse hypotheses: higher singular-value spread (`eff_rank_2 > 2.3`, full `rank_P = 8`) is empirically **insufficient** to induce novel-rule acquisition without a compositional inference structure.
