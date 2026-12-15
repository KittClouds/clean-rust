# Resolving vs Redundant Evidence Atlas (`Pop_K_Canon_216` & `Pop_G_Coord_85`)

All results are reported directly from [DYNAMICAL-BRIDGE-MATCHED-RESULTS.json](file:///c:/code land/clean-rust/experiments/fpi-00-adaptive-continuity-0b2biiidyn-v01/DYNAMICAL-BRIDGE-MATCHED-RESULTS.json) on the jointly admitted subset (`216/216` `04->05 K`, `85/85` `04->05 G`, `215/216` `05->04 K`, `85/85` `05->04 G`) alongside unconditional intent means.

## 1. Resolving Branch (`B4` Initially Unresolved 8 Queries — Jointly Admitted Raw Episode Means)

| Arm | `04->05 Pop_K` Acc / CLL | `04->05 Pop_G` Acc / CLL | `05->04 Pop_K` Acc / CLL | `05->04 Pop_G` Acc / CLL | Pres. `det_dH0` Range |
|---|---:|---:|---:|---:|---:|
| `D00_Empty_Recip` | `0.3443 / 1.1006` | `0.3221 / 1.1046` | `0.3500 / 1.0961` | `0.3618 / 1.0919` | `~0.0` (from high H0) |
| `D01_G09_Reader_Bridge` | `0.2257 / 1.3973` | `0.2544 / 1.3651` | `0.2320 / 1.4264` | `0.2132 / 1.4117` | `+0.035 to +0.055` |
| `D02_G10_Hybrid_Bridge` | `0.2917 / 1.2669` | `0.2735 / 1.2767` | `0.2581 / 1.3040` | `0.2382 / 1.2737` | `+0.034 to +0.064` |
| `D03_G05_Gauge_Bridge` *(no H0)* | `0.4375 / 1.0025` | `0.4265 / 1.0403` | `0.4512 / 0.9948` | `0.4559 / 1.0341` | high H0 base (`0.97–1.04`) |
| `D04_Dual_Raw_Action` | `0.2546 / 1.2757` | `0.2265 / 1.3098` | `0.2610 / 1.2642` | `0.2574 / 1.2324` | `+0.046 to +0.067` |
| `D05_Dual_Core_Proj` | `0.2477 / 1.2807` | `0.2353 / 1.3216` | `0.2674 / 1.2431` | `0.2912 / 1.2176` | `+0.049 to +0.069` |
| `D05_Frozen` *(no update)* | `0.3252 / 1.1691` | `0.3529 / 1.1501` | `0.3233 / 1.1380` | `0.3368 / 1.1102` | `0.0000` (exact freeze) |
| `D06_Core_Coupled_Hybrid` | `0.2477 / 1.2804` | `0.2353 / 1.3212` | `0.2680 / 1.2427` | `0.2912 / 1.2172` | `+0.049 to +0.069` |
| `D07_Reader_Plus_Rnd_Null` | `0.2378 / 1.3251` | `0.2441 / 1.3268` | `0.2465 / 1.3478` | `0.2074 / 1.3470` | `+0.049 to +0.075` |
| `D08_Direct_TRAIN_Ridge` | `0.2749 / 1.2987` | `0.2500 / 1.3057` | `0.2547 / 1.3196` | `0.2412 / 1.2943` | `+0.036 to +0.066` |
| `D09_Compiled_Empty_Donor` | `0.3345 / 1.0995` | `0.3309 / 1.1028` | `0.3395 / 1.0962` | `0.3426 / 1.0934` | `-0.003 to +0.006` |
| `D10_Compiled_Sham_Donor` | `0.3617 / 1.1611` | `0.3382 / 1.1941` | `0.3349 / 1.1770` | `0.3750 / 1.1217` | `-0.098 to -0.030` |
| `D11_Recip_Clean_P` *(same-host)* | **`0.5642 / 0.8203`** | **`0.5632 / 0.8393`** | **`0.6413 / 0.7430`** | **`0.6441 / 0.7213`** | **`+0.012 to +0.023`** |
| Exact GF(3) Posterior | `1.0000 / 0.0000` | `1.0000 / 0.0000` | `1.0000 / 0.0000` | `1.0000 / 0.0000` | exact `0.0` regret |

- Notice `D04_Gamma0_Diag` and `D05_Gamma0_Diag` were identical to 6 decimal places to `D04_Dual_Raw_Action` and `D05_Dual_Core_Proj` (because boundary clipping `||n|| <= rho` dominates the tiny `1e-3 * mean(s^2)` ridge).
- Notice on `Redundant` continuation (`04->05 Pop_K`), `D05_Dual_Core_Proj` preserved `H0` knowledge (`det_dH0 = +0.0619` nat vs `D05_Frozen`), slightly larger than `D11_Recip_Clean_P` (`+0.0116` nat) and exceeding the `<= 0.05` nat target on `Pop_K` (`+0.0619` Redundant, `+0.0693` Resolving) due to `t=0` clipping.
