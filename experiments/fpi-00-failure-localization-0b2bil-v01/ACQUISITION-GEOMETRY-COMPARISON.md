# FPI-00 Stage 0B.2B-I-L — Acquisition Geometry Comparison (`k_supp = 8`, Gate 08)

Comparison of acquired fast-weight `P[:, 0]` spectra, span residuals, and contraction behavior in `P1_PlasticCTM_FastP_T4_W64` across three worlds at matched support count `k_supp = 8` (`72` episodes, `576` updates each), **without any rank regularization or multi-head intervention**.

## 1. Side-by-Side `P` Spectrum & Span Table (`k_supp = 8`)

| Seed | World (`Outcome`) | Nonzero `P` | Num Rank (`>1e-6`, 8 upd) | `eff_rank_1` | `eff_rank_2` | Top-1 Energy Share | Spec / Frob Norm | `rank_Z` / `rank_E` | Out-Span Col / Row Res | `max_contraction_err` |
|---|---|---:|---:|---:|---:|---:|---:|---|---|---:|
| `20261204` | `0B.2B-I-P DEV_TUNE` (Failed) | `72/72` | `— (k32: 12)` | `2.3053` | `1.6167` | `0.85105` | `1.8700 / 2.0296` | `—` | `—` | `2.4e-7` |
| `20261204` | `L3` Fixed (`1.0000` PASS) | `72/72` | `6` | `2.2186` | `1.7564` | `0.76246` | `2.4623 / 2.8254` | `8 / 7` | `5.26e-8 / 5.50e-8` | `4.8e-7` |
| `20261204` | `L4` Two-Op (`0.9991` PASS) | `72/72` | `6` | `2.6654` | `2.1132` | `0.67700` | `1.7072 / 2.0846` | `8 / 7` | `6.86e-8 / 5.51e-8` | `4.8e-7` |
| `20261205` | `0B.2B-I-P DEV_TUNE` (Failed) | `72/72` | `— (k32: 9)` | `1.9293` | `1.2504` | `0.94836` | `1.2458 / 1.2790` | `—` | `—` | `4.8e-7` |
| `20261205` | `L3` Fixed (`1.0000` PASS) | `72/72` | `4` | **`1.2971`** | **`1.0311`** | **`0.99501`** | `2.1640 / 2.1695` | `8 / 6` | `4.82e-8 / 5.19e-8` | `4.8e-7` |
| `20261205` | `L4` Two-Op (`1.0000` PASS) | `72/72` | `7` | `2.4951` | `1.9380` | `0.70429` | `1.1869 / 1.4122` | `8 / 8` | `6.27e-8 / 5.27e-8` | `4.8e-7` |

*(Zero clip hits `0/576` and zero skipped steps `0/576` across every row; `span_bound_holds = true` (`rank_P <= min(rank_Z, rank_E)`) in all cases; predecessor `DEV_TUNE` `k=32` span values preserved in pilot anatomy.)*

## 2. Mechanistic Observations (Descriptive, Not Causal Proof)

1. **Rank-1 suffices for exact fixed computation, and `eff_rank_2 ~ 1.94–2.11` suffices for `100%` L4 switching:** Notice `L3 s20261205` executes `100.0%` cleanly with `eff_rank_2 = 1.0311` (`top1 = 99.5%`), and `L4` executes `99.91%–100.0%` `r81 vs r83` switching cleanly with `eff_rank_2 = 1.9380–2.1132` (`top1 = 67.7–70.4%`)—consistent with Gate 02's constructive witness showing that latent dimension does not force high matrix rank.
2. **Comparison to failed `135`-rule pilot:** On `L4`, successful `P` exhibits higher `eff_rank_2` (`1.94–2.11` vs `1.25–1.62` in predecessor `DEV_TUNE k=8`) and lower top-1 dominance (`67.7–70.4%` vs `85.1–94.8%`), preserved strictly as an observational hypothesis pending any future causal rank study.
