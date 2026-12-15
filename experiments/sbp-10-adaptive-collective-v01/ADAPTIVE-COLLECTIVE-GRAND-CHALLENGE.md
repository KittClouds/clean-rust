# ADAPTIVE-COLLECTIVE-GRAND-CHALLENGE · FIREFLY XII (`SBP-10 Stage F`)

Evaluated `7` policies across `4` families (`5 EVAL_SEEDS x 24 = 120` paired episodes/cell, `T=500`). `DEV`-selected fixed baseline: `M2_grouped_cow`.

| Family | Policy | Step Loss | Total Loss | Valid Cov | Joint Succ | Worst Role | Prot Err | Known-Stale | Unseen Global | Switches | Mig Fail |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `F1_stationary` | `fixed_best_sched` | 0.01406 | 7.03 | 0.9503 | 0.9503 | 0.9302 | 0.0000 | 0 | 0 | 0.00 | 0.00 |
| `F1_stationary` | `fixed_plus_inquiry` | 0.00461 | 2.30 | 0.9980 | 0.9980 | 0.9945 | 0.0000 | 0 | 0 | 0.00 | 0.00 |
| `F1_stationary` | `simple_adaptive` | 0.03865 | 19.33 | 0.9501 | 0.9501 | 0.9301 | 0.0000 | 0 | 0 | 9.96 | 0.00 |
| `F1_stationary` | `simple_adaptive_plus_inquiry` | 0.00526 | 2.63 | 0.9979 | 0.9979 | 0.9942 | 0.0000 | 0 | 0 | 9.96 | 0.00 |
| `F1_stationary` | `centralized_same_info` | 0.00542 | 2.71 | 0.9961 | 0.9961 | 0.9900 | 0.0000 | 0 | 0 | 7.22 | 0.00 |
| `F1_stationary` | `CCOR_candidate` | 0.00542 | 2.71 | 0.9961 | 0.9961 | 0.9900 | 0.0000 | 0 | 0 | 7.22 | 0.00 |
| `F1_stationary` | `sham_regulation` | 0.03864 | 19.32 | 0.9503 | 0.9503 | 0.9302 | 0.0000 | 0 | 0 | 0.00 | 0.00 |
| `F2_slow_crossover` | `fixed_best_sched` | 0.10150 | 50.75 | 0.8382 | 0.8242 | 0.7873 | 0.0000 | 0 | 1109 | 0.00 | 0.00 |
| `F2_slow_crossover` | `fixed_plus_inquiry` | 0.07375 | 36.88 | 0.9935 | 0.9746 | 0.9598 | 0.0000 | 0 | 1142 | 0.00 | 0.00 |
| `F2_slow_crossover` | `simple_adaptive` | 0.22552 | 112.76 | 0.8311 | 0.8173 | 0.7800 | 0.0000 | 0 | 1109 | 25.08 | 0.00 |
| `F2_slow_crossover` | `simple_adaptive_plus_inquiry` | 0.07753 | 38.77 | 0.9853 | 0.9667 | 0.9494 | 0.0000 | 0 | 1142 | 25.08 | 0.00 |
| `F2_slow_crossover` | `centralized_same_info` | 0.07759 | 38.79 | 0.9731 | 0.9553 | 0.9358 | 0.0000 | 0 | 1114 | 8.44 | 0.00 |
| `F2_slow_crossover` | `CCOR_candidate` | 0.07759 | 38.79 | 0.9731 | 0.9553 | 0.9358 | 0.0000 | 0 | 1114 | 8.44 | 0.00 |
| `F2_slow_crossover` | `sham_regulation` | 0.22431 | 112.16 | 0.8382 | 0.8242 | 0.7873 | 0.0000 | 0 | 1109 | 0.00 | 0.00 |
| `F3_rapid_conflict_fault` | `fixed_best_sched` | 0.09665 | 48.32 | 0.8444 | 0.8315 | 0.7955 | 0.0000 | 0 | 1014 | 0.00 | 0.00 |
| `F3_rapid_conflict_fault` | `fixed_plus_inquiry` | 0.07639 | 38.20 | 0.9753 | 0.9578 | 0.9383 | 0.0000 | 0 | 1086 | 0.00 | 0.00 |
| `F3_rapid_conflict_fault` | `simple_adaptive` | 0.22506 | 112.53 | 0.8118 | 0.7998 | 0.7628 | 0.0000 | 0 | 1014 | 81.83 | 0.00 |
| `F3_rapid_conflict_fault` | `simple_adaptive_plus_inquiry` | 0.09145 | 45.73 | 0.9391 | 0.9226 | 0.8967 | 0.0000 | 0 | 1086 | 81.83 | 0.00 |
| `F3_rapid_conflict_fault` | `centralized_same_info` | 0.08385 | 41.92 | 0.9170 | 0.9033 | 0.8746 | 0.0000 | 0 | 950 | 14.38 | 0.00 |
| `F3_rapid_conflict_fault` | `CCOR_candidate` | 0.08385 | 41.92 | 0.9170 | 0.9033 | 0.8746 | 0.0000 | 0 | 950 | 14.38 | 0.00 |
| `F3_rapid_conflict_fault` | `sham_regulation` | 0.21848 | 109.24 | 0.8444 | 0.8315 | 0.7955 | 0.0000 | 0 | 1014 | 0.00 | 0.00 |
| `F4_no_safe_reorg` | `fixed_best_sched` | 0.14072 | 70.36 | 0.7847 | 0.7665 | 0.7270 | 0.0000 | 0 | 1593 | 0.00 | 0.00 |
| `F4_no_safe_reorg` | `fixed_plus_inquiry` | 0.14072 | 70.36 | 0.7847 | 0.7665 | 0.7270 | 0.0000 | 0 | 1593 | 0.00 | 0.00 |
| `F4_no_safe_reorg` | `simple_adaptive` | 0.24958 | 124.79 | 0.0000 | 0.0387 | 0.0214 | 0.0000 | 0 | 0 | 0.00 | 496.03 |
| `F4_no_safe_reorg` | `simple_adaptive_plus_inquiry` | 0.24312 | 121.56 | 0.0000 | 0.0387 | 0.0214 | 0.0000 | 0 | 0 | 0.00 | 496.03 |
| `F4_no_safe_reorg` | `centralized_same_info` | 0.24312 | 121.56 | 0.0000 | 0.0387 | 0.0214 | 0.0000 | 0 | 0 | 0.00 | 497.04 |
| `F4_no_safe_reorg` | `CCOR_candidate` | 0.24312 | 121.56 | 0.0000 | 0.0387 | 0.0214 | 0.0000 | 0 | 0 | 0.00 | 497.04 |
| `F4_no_safe_reorg` | `sham_regulation` | 0.30956 | 154.78 | 0.7847 | 0.7665 | 0.7270 | 0.0000 | 0 | 1593 | 0.00 | 0.00 |

## Gate Disposition (`6B`–`6G`)

- **Engineering Gate (`6D` Slow Crossover):** `CCOR_candidate` (`0.07759`) vs `fixed_plus_inquiry` (`0.07375`): **`-5.20%` reduction** (`abs=-0.00384`, Ep CI [-0.00460, -0.00310], Fam [-0.00494, -0.00256]); vs `simple_adaptive_plus_inquiry`: **`-0.07%`** (`abs=-0.00006`, Ep CI [-0.00080, +0.00069]). **Gate `6D` Pass: `False`**.
- **Stationary Guard (`6F` Family 1):** Extra step loss `CCOR - fixed_best_sched = -0.00864` (`Ep CI_hi = -0.00826 <= 0.02`: `True`).
- **Operational Cost Sensitivity (`0.5x` / `2.0x`):** `0.5x`: `CCOR=0.06798` vs `simple_inq=0.06787` vs `fixed_inq=0.06501`; `2.0x`: `CCOR=0.09114` vs `simple_inq=0.09328` vs `fixed_inq=0.08770`.
- **Extensions (`T=100 / 1000`):** `T=100`: `CCOR=0.10550` vs `fixed_inq=0.08927`; `T=1000`: `CCOR=0.06702` vs `fixed_inq=0.06465`.
