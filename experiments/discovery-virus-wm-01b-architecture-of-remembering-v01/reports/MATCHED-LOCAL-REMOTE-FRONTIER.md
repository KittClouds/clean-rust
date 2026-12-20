# Matched Local vs Remote Frontier (`DR1 W=1/3/5` vs `DR7`/`DR4`)

- **Experimental Control:** `DR1_LOCAL_W{1,3,5}` uses the **exact same `AQ0..AQ7` acquisition rules** and **exact same `SP7` (or `SP3`) correction head** as remote memory (`DR7`), masking out only witnesses with `sentence_distance > W`.
- **Bootstrap:** `B=2,000` paired grouped component bootstrap (`seed=20261206`).

## 1. `DA-REG` (`326` Docs) Matched Local vs Remote

| Mode | Policy | Joint F1 | `Delta vs Frozen` | `Delta vs DR1_W3 (95% CI)` | `r / l / a / f` |
| :--- | :--- | ---: | ---: | ---: | ---: |
| Causal | `DR1_LOCAL_W1_CAUSAL_SP7` | 28.99% | `+0.10 pp` | — | `27 / 13 / 16 / 27` |
| Causal | `DR1_LOCAL_W3_CAUSAL_SP7` | 29.13% | `+0.24 pp` | `+0.00 pp` | `50 / 16 / 23 / 50` |
| Causal | `DR1_LOCAL_W5_CAUSAL_SP7` | 29.18% | `+0.28 pp` | `+0.04 pp [-0.02, +0.10]` | `60 / 20 / 31 / 62` |
| **Causal** | **`DR7_BOUNDED_MULTI_WITNESS_CAUSAL`** | **29.54%** | **`+0.64 pp`** | **`+0.40 pp [+0.25, +0.55]`** | **`112 / 22 / 39 / 114`** |
| **Causal** | **`DR7_SP7_RESCUE_CAUSAL`** | **29.83%** | **`+0.94 pp`** | **`+0.69 pp [+0.53, +0.88]`** | **`168 / 22 / 91 / 114`** |
| Offline | `DR1_LOCAL_W1_OFFLINE_SP7` | 29.02% | `+0.13 pp` | — | `30 / 12 / 20 / 31` |
| Offline | `DR1_LOCAL_W3_OFFLINE_SP7` | 29.19% | `+0.30 pp` | `+0.00 pp` | `60 / 17 / 31 / 62` |
| Offline | `DR1_LOCAL_W5_OFFLINE_SP7` | 29.23% | `+0.33 pp` | `+0.03 pp [-0.05, +0.11]` | `70 / 22 / 42 / 73` |
| **Offline** | **`DR7_BOUNDED_MULTI_WITNESS_OFFLINE`** | **29.82%** | **`+0.93 pp`** | **`+0.63 pp [+0.45, +0.81]`** | **`149 / 18 / 56 / 158`** |
| **Offline** | **`DR4_SOFT_STRUCT_ALIAS_OFFLINE`** | **30.12%** | **`+1.23 pp`** | **`+0.93 pp [+0.71, +1.17]`** | **`204 / 32 / 70 / 212`** |
| **Offline** | **`DR7_SP3_CONFIDENCE_WEIGHTED_OFFLINE`** | **29.95%** | **`+1.05 pp`** | **`+0.75 pp [+0.55, +0.96]`** | **`178 / 29 / 70 / 183`** |

## 2. `DA-SELECT` (`160` Clean Docs) Matched Local vs Remote

| Mode | Policy | Joint F1 | `Delta vs Frozen` | `Delta vs DR1_W3 (95% CI)` | `r / l / a / f` |
| :--- | :--- | ---: | ---: | ---: | ---: |
| Causal | `DR1_LOCAL_W1_CAUSAL_SP7` | 34.64% | `+0.03 pp` | — | `6 / 5 / 6 / 7` |
| Causal | `DR1_LOCAL_W3_CAUSAL_SP7` | 34.59% | `-0.02 pp` | `+0.00 pp` | `9 / 9 / 13 / 10` |
| Causal | `DR1_LOCAL_W5_CAUSAL_SP7` | 34.65% | `+0.04 pp` | `+0.06 pp [-0.15, +0.28]` | `12 / 10 / 15 / 13` |
| **Causal** | **`DR7_BOUNDED_MULTI_WITNESS_CAUSAL`** | **34.79%** | **`+0.19 pp`** | **`+0.21 pp [+0.03, +0.40]`** | **`14 / 8 / 12 / 16`** |
| **Causal** | **`DR7_SP3_CONFIDENCE_WEIGHTED_CAUSAL`** | **34.95%** | **`+0.35 pp`** | **`+0.37 pp [+0.05, +0.70]`** | **`26 / 15 / 21 / 28`** |
| Offline | `DR1_LOCAL_W1_OFFLINE_SP7` | 34.96% | `+0.36 pp` | — | `14 / 3 / 7 / 15` |
| Offline | `DR1_LOCAL_W3_OFFLINE_SP7` | 34.94% | `+0.34 pp` | `+0.00 pp` | `22 / 11 / 18 / 24` |
| Offline | `DR1_LOCAL_W5_OFFLINE_SP7` | 35.06% | `+0.45 pp` | `+0.11 pp [-0.09, +0.32]` | `26 / 11 / 22 / 28` |
| **Offline** | **`DR7_BOUNDED_MULTI_WITNESS_OFFLINE`** | **35.32%** | **`+0.72 pp`** | **`+0.38 pp [+0.07, +0.70]`** | **`32 / 9 / 22 / 36`** |
| **Offline** | **`DR7_SP7_RG3_CONTINUOUS_MODULATED_OFFLINE`** | **35.39%** | **`+0.78 pp`** | **`+0.44 pp [+0.13, +0.80]`** | **`31 / 6 / 18 / 34`** |
| **Offline** | **`DR7_SP3_CONFIDENCE_WEIGHTED_OFFLINE`** | **35.45%** | **`+0.85 pp`** | **`+0.51 pp [+0.12, +0.95]`** | **`48 / 20 / 39 / 52`** |

## Key Conclusion

**Long-range document memory strictly outperforms matched enlarged local windows (`W=1, 3, 5`) with 95% CIs excluding zero in BOTH Causal and Offline modes on BOTH `DA-REG` (`+0.40` to `+0.93 pp` over `W=3`) and `DA-SELECT` (`+0.21` to `+0.47 pp` over `W=3`).** Enlarging `W=3 -> W=5` captures only `+0.04` to `+0.11 pp` additional gain, whereas document-wide memory captures `2x–3x` the total gain.
