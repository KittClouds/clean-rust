# DEVELOPMENTAL TRANSPLANTATION RESULTS (`REC-09`, `T0..T11`)

## Live `N1` Twins (`D0_STILLWATER` `tau_B=512` → `D1_TEMPEST` `tau_B=217`, `n=128`, 3rd env `period=384`)

| Arm | Probes | Inv Ticks | Net/life | Sw | `T_probe` | `T_net` | `T_interval` | `T_hits` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `T0_NONE` | 14 | 118 | 175,036 | 3 | 0.0000 | 0.0000 | 0.0000 | 0.0000 |
| `T1_COMPLETE` | 18 | 151 | 182,241 | 3 | 1.0000 | 1.0000 | 1.0000 | 1.0000 |
| **`T2_VISC_ONLY`** | **19** | 154 | 178,408 | 3 | **1.1134** | **0.4681** | **1.0897** | **0.4994** |
| **`T3_UTIL_ONLY`** | **14** | 118 | **175,036** | 3 | **0.0000** | **0.0000** | **0.0000** | **0.0000** |
| `T4_TASK_K_ONLY` | 15 | 126 | 178,184 | 3 | 0.2361 | 0.4370 | 0.2963 | 0.4253 |
| `T5_AGE_ONLY` | 16 | 133 | 176,908 | 4 | 0.4888 | 0.2598 | 0.5304 | 0.2061 |
| `T6_VISC_PLUS_AGE` | 19 | 158 | 179,001 | 3 | 1.2342 | 0.5504 | 1.1835 | 0.5340 |
| `T7_VISC_RESET` | 24 | 198 | 177,141 | 4 | — | — | — | — |
| `T8_REL_SHUFFLE` | 19 | 155 | 179,514 | 3 | 1.1208 | 0.6215 | 1.0941 | 0.6426 |
| `T9_RAND_VISC_MAG` | 20 | 161 | 179,344 | 3 | 1.3160 | 0.5980 | 1.2434 | 0.5575 |
| `T10_SHAM` | 14 | 118 | 175,036 | 3 | **0.0000** | **0.0000** | **0.0000** | **0.0000** |
| `T11_FIXED_CD` | 25 | 202 | 180,412 | 4 | 2.5260 | 0.7462 | 1.9370 | 0.7039 |

## Additional Stress Controls & Discriminating Relationship Shuffle

- **`D2_DESERT` (pure VOID, `N1`):** `don_tauB = 151` vs `stat_tauB = 512` (`T0=175,036`, `T1=174,225`, `T2=179,123`, `T3=175,036`). Unexpected finding: random 8-tick coin-flip blips trigger `V_ASYM`'s sharp `nu >> 2` release, leaving `D2` *more* probe-happy than stationary `D0`!
- **`D3_DECEIVER` (`N1`):** `don_tauB = 474` vs `stat_tauB = 512` (`T0=175,036`, `T1=177,734`, `T2=176,852`, `T3=175,036`).
- **`D_DISC_REL_SHUFFLE` (`N1`, `REL_B` stable 50%, `REL_COOP` volatile 100%/50%):** `dev_tauB = 469`, `dev_tauCOOP = 400` | `unshuf_net = 163,232` vs `shuf_net = 163,247` (`+15`, `unshuf_coop = 79` vs `shuf_coop = 78`).

## Interpretation

- **Causal state dissociation (`V` vs `J`) SURVIVES live embodiment:** `T2_VISC_ONLY` transfers **`1.1134`** of probe count and **`0.4681`** of net utility; `T3_UTIL_ONLY` transfers **`0.0000`** on every metric!
- **Task knowledge `K` accounts for ~44% of utility transfer (`T4_TASK_K_ONLY = 0.4370`).**
- **Relationship-specific viscosity is NOT supported:** `T8_REL_SHUFFLE` (`0.6215` net) and `T9_RAND_VISC_MAG` (`0.5980` net) match or beat `T2_VISC_ONLY` (`0.4681`), and `D_DISC` swap difference is `+15` (`0.009%`). A global scalar resistance captures the effect.
