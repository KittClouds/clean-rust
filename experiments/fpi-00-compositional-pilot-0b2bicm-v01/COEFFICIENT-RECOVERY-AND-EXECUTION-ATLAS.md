# FPI-00 Stage 0B.2B-I-CM — Coefficient Recovery & Execution Atlas (`Gate 09 / 10`)

Evaluated across `108` opened `DEV_TUNE` episodes per branch for all arms containing `C_omega` (`M01`, `M10`, `M11`).

## 1. Per-Coefficient Recovery, Joint Recovery & Entropy on Native Branch

| Fit | Eval Set | `[w0, w1, w2, w3, b]` Per-Coeff Acc | Mean Coeff Acc | Joint Exact $\omega$ | Support-Consistent Modal | Entropy (`nat`) |
|---|---|---|---:|---:|---:|---:|
| `K_M01_s20261204` | `TUNE_K` | `[0.324, 0.333, 0.417, 0.500, 1.000]` | `0.5148` | `0.0093` | `0.0093` | `0.8111` |
| `K_M01_s20261205` | `TUNE_K` | `[0.333, 0.398, 0.389, 0.398, 0.963]` | `0.4963` | `0.0093` | `0.0093` | `0.8617` |
| `K_M10_s20261204` | `TUNE_K` | `[0.241, 0.278, 0.296, 0.278, 0.315]` | `0.2815` | `0.1019` | `0.1019` | `0.8425` |
| `K_M10_s20261205` | `TUNE_K` | `[0.361, 0.361, 0.250, 0.296, 0.139]` | `0.2815` | `0.0000` | `0.0000` | `0.9491` |
| **`K_M11_s20261204`** | `TUNE_K` | **`[0.519, 0.546, 0.528, 0.556, 1.000]`** | **`0.6296`** | **`0.4444`** | **`0.4444`** | `0.5111` |
| **`K_M11_s20261205`** | `TUNE_K` | **`[0.417, 0.444, 0.528, 0.537, 0.944]`** | **`0.5741`** | **`0.3333`** | **`0.3333`** | `0.5933` |
| `R_M01_s20261204` | `TUNE_R` | — | `0.3426` | `0.0093` | — | — |
| `R_M10_s20261204` | `TUNE_R` | — | `0.3056` | `0.0000` | — | — |
| `R_M11_s20261204` | `TUNE_R` | — | `0.2870` | `0.0185` | — | — |
| `R_M01_s20261205` | `TUNE_R` | — | `0.3315` | `0.0000` | — | — |
| `R_M10_s20261205` | `TUNE_R` | — | `0.3296` | `0.0000` | — | — |
| `R_M11_s20261205` | `TUNE_R` | — | `0.3407` | `0.0000` | — | — |

## 2. Diagnostic Observations

1. **Intercept `b` Acquired First (`94.4–100.0%`):** Under randomized support order on `Branch K`, extracting $b = y(0) \bmod 3$ requires reading one point (`0`), whereas extracting $w_i = (y(e_i) - y(0)) \bmod 3$ requires subtracting two order-randomized slots! Both `K_M01` and `K_M11` solve `b` to `94–100%`, while only `K_M11` pairs exact `b` with `42–56%` individual $w_i$ recovery (`33.3–44.4%` joint exact `5`-vector recovery).
2. **`K_M10` Label-Permutation Symmetry Ambiguity:** Without offline auxiliary coefficient labels, `K_M10_s20261204` reaches `41.49%` query accuracy (`10.19%` joint match) — notice `conv3` admits discrete global coordinate/offset relabelings if `x` and `omega` co-vary differently? No, `C_omega` sees no `x` at query time, so partial `41.5%` reflects slower optimization escape from the uniform saddle rather than gauge ambiguity.
