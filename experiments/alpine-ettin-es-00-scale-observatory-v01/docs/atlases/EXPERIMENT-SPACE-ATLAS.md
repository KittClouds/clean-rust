# ES-00D Experiment-space atlas

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

**Design.** K = 2, pool = 2^n for n ∈ {7, 10, 14, 17, 20}, noise-free, 30 tasks per cell. Pure scoring cost is measured separately
(D:scoring_cost).

**Scoring cost.** Exhaustive EIG per decision grows roughly linearly in pool size (local α 1.09–1.13 from 2^10 to 2^20; 1.9 s per
decision at 2^20). R32 is flat (α ≤ 0.34; ~0.5 ms). CA evaluates ~160 candidates (α ≤ 0.19) and reached the exhaustive best score in every
measured decision.

**Acquisition.** All policies solve 100 %. A4 crosses 1 s per task between 2^14 and 2^17 and times out at 2^20. A2, CA and A4 use essentially the same
number of observations (≤ 0.1 apart). A6 and A7 s31/s33 use more; A7 s32 matches A2. A2 has the lowest J at every declared observation price. Candidate scoring dominates exhaustive
acquisition above ~2^14 candidates. Recruiters keep the same observation count at flat cost, so exhaustive scoring is unnecessary at
these scales.

---

## Pure scoring cost per decision (K = 2, explicit pools)

| n | pool | exhaustive_median_s | r32_median_s | ca_median_s | ca_evaluated_median | r32_best_fraction_of_exhaustive | ca_best_fraction_of_exhaustive | pool_bytes | cell_peak_commit_mib |
|---|---|---|---|---|---|---|---|---|---|
| 7 | 128 | 2.35e-04 | 1.71e-04 | 0.002 | 42.000 | 1.000 | 1.000 | 7168 | 534.105 |
| 10 | 1024 | 9.07e-04 | 1.93e-04 | 0.003 | 80.000 | 0.981 | 1.000 | 81920 | 535.086 |
| 14 | 16384 | 0.019 | 1.94e-04 | 0.005 | 112.000 | 1.000 | 1.000 | 1835008 | 557.281 |
| 17 | 131072 | 0.185 | 3.97e-04 | 0.006 | 136.000 | 0.983 | 1.000 | 17825792 | 730.715 |
| 20 | 1048576 | 1.924 | 4.71e-04 | 0.008 | 160.000 | 0.992 | 1.000 | 167772160 | 912.926 |

## Acquisition by pool size (30 tasks per cell)

| n | pool | policy | seed | solved_rate | mean_obs | plan_s_per_decision_median | plan_s_per_task_median | cell_peak_commit_mib |
|---|---|---|---|---|---|---|---|---|
| 7 | 128 | A1_random | s0 | 1.000 | 5.733 | 2.20e-05 | 1.13e-04 | 1375.035 |
| 7 | 128 | A2_canonical | s0 | 1.000 | 3.000 | 1.06e-05 | 3.18e-05 | 1375.293 |
| 7 | 128 | A4_exact_eig | s0 | 1.000 | 3.000 | 2.06e-04 | 6.17e-04 | 1375.074 |
| 7 | 128 | A6_learned | s31 | 1.000 | 3.000 | 0.004 | 0.013 | 1408.734 |
| 7 | 128 | A6_learned | s32 | 1.000 | 3.000 | 0.005 | 0.014 | 1409.383 |
| 7 | 128 | A6_learned | s33 | 1.000 | 3.000 | 0.005 | 0.016 | 1408.953 |
| 7 | 128 | A7_learned_plus_exact | s31 | 1.000 | 3.000 | 0.010 | 0.029 | 1410.090 |
| 7 | 128 | A7_learned_plus_exact | s32 | 1.000 | 3.000 | 0.006 | 0.017 | 1410.027 |
| 7 | 128 | A7_learned_plus_exact | s33 | 1.000 | 3.000 | 0.006 | 0.017 | 1409.668 |
| 7 | 128 | CA_coordinate_ascent | s0 | 1.000 | 3.000 | 0.003 | 0.010 | 1375.863 |
| 7 | 128 | R32_random_plus_exact | s0 | 1.000 | 3.000 | 2.38e-04 | 7.14e-04 | 1374.828 |
| 10 | 1024 | A1_random | s0 | 1.000 | 6.333 | 1.64e-05 | 1.11e-04 | 1375.391 |
| 10 | 1024 | A2_canonical | s0 | 1.000 | 3.967 | 1.80e-05 | 6.96e-05 | 1375.066 |
| 10 | 1024 | A4_exact_eig | s0 | 1.000 | 4.000 | 8.52e-04 | 0.003 | 1375.273 |
| 10 | 1024 | A6_learned | s31 | 1.000 | 4.033 | 0.008 | 0.031 | 1409.199 |
| 10 | 1024 | A6_learned | s32 | 1.000 | 4.167 | 0.006 | 0.026 | 1409.613 |
| 10 | 1024 | A6_learned | s33 | 1.000 | 4.000 | 0.008 | 0.031 | 1409.164 |
| 10 | 1024 | A7_learned_plus_exact | s31 | 1.000 | 3.967 | 0.017 | 0.067 | 1409.840 |
| 10 | 1024 | A7_learned_plus_exact | s32 | 1.000 | 4.000 | 0.010 | 0.041 | 1409.988 |
| 10 | 1024 | A7_learned_plus_exact | s33 | 1.000 | 4.000 | 0.009 | 0.034 | 1409.977 |
| 10 | 1024 | CA_coordinate_ascent | s0 | 1.000 | 4.000 | 0.004 | 0.014 | 1375.012 |
| 10 | 1024 | R32_random_plus_exact | s0 | 1.000 | 4.000 | 2.70e-04 | 0.001 | 1375.496 |
| 14 | 16384 | A1_random | s0 | 1.000 | 7.500 | 1.53e-05 | 1.20e-04 | 1375.281 |
| 14 | 16384 | A2_canonical | s0 | 1.000 | 4.000 | 1.83e-05 | 7.33e-05 | 1375.090 |
| 14 | 16384 | A4_exact_eig | s0 | 1.000 | 4.000 | 0.020 | 0.079 | 1398.664 |
| 14 | 16384 | A6_learned | s31 | 1.000 | 5.967 | 0.009 | 0.052 | 1409.156 |
| 14 | 16384 | A6_learned | s32 | 1.000 | 5.000 | 0.010 | 0.048 | 1409.109 |
| 14 | 16384 | A6_learned | s33 | 1.000 | 4.867 | 0.010 | 0.049 | 1408.879 |
| 14 | 16384 | A7_learned_plus_exact | s31 | 1.000 | 5.000 | 0.015 | 0.075 | 1409.598 |
| 14 | 16384 | A7_learned_plus_exact | s32 | 1.000 | 4.000 | 0.012 | 0.049 | 1410.480 |
| 14 | 16384 | A7_learned_plus_exact | s33 | 1.000 | 4.533 | 0.013 | 0.059 | 1411.145 |
| 14 | 16384 | CA_coordinate_ascent | s0 | 1.000 | 4.000 | 0.005 | 0.022 | 1375.227 |
| 14 | 16384 | R32_random_plus_exact | s0 | 1.000 | 4.300 | 2.18e-04 | 9.17e-04 | 1374.953 |
| 17 | 131072 | A1_random | s0 | 1.000 | 8.100 | 2.12e-05 | 1.70e-04 | 1374.641 |
| 17 | 131072 | A2_canonical | s0 | 1.000 | 4.767 | 2.09e-05 | 1.03e-04 | 1375.293 |
| 17 | 131072 | A4_exact_eig | s0 | 1.000 | 4.833 | 0.230 | 1.134 | 1573.855 |
| 17 | 131072 | A6_learned | s31 | 1.000 | 6.200 | 0.010 | 0.066 | 1409.184 |
| 17 | 131072 | A6_learned | s32 | 1.000 | 5.567 | 0.013 | 0.074 | 1409.785 |
| 17 | 131072 | A6_learned | s33 | 1.000 | 5.633 | 0.014 | 0.079 | 1409.180 |
| 17 | 131072 | A7_learned_plus_exact | s31 | 1.000 | 5.733 | 0.016 | 0.093 | 1409.516 |
| 17 | 131072 | A7_learned_plus_exact | s32 | 1.000 | 4.900 | 0.016 | 0.078 | 1409.961 |
| 17 | 131072 | A7_learned_plus_exact | s33 | 1.000 | 5.000 | 0.016 | 0.079 | 1410.062 |
| 17 | 131072 | CA_coordinate_ascent | s0 | 1.000 | 4.900 | 0.007 | 0.036 | 1375.809 |
| 17 | 131072 | R32_random_plus_exact | s0 | 1.000 | 4.967 | 2.75e-04 | 0.001 | 1374.777 |
| 20 | 1048576 | A1_random | s0 | 1.000 | 8.467 | 2.26e-05 | 1.91e-04 | 1374.852 |
| 20 | 1048576 | A2_canonical | s0 | 1.000 | 5.000 | 1.70e-05 | 8.51e-05 | 1375.316 |
| 20 | 1048576 | A6_learned | s31 | 1.000 | 7.133 | 0.013 | 0.089 | 1409.648 |
| 20 | 1048576 | A6_learned | s32 | 1.000 | 6.300 | 0.013 | 0.084 | 1409.344 |
| 20 | 1048576 | A6_learned | s33 | 1.000 | 6.067 | 0.027 | 0.165 | 1408.938 |
| 20 | 1048576 | A7_learned_plus_exact | s31 | 1.000 | 6.133 | 0.018 | 0.109 | 1410.395 |
| 20 | 1048576 | A7_learned_plus_exact | s32 | 1.000 | 5.000 | 0.022 | 0.111 | 1409.238 |
| 20 | 1048576 | A7_learned_plus_exact | s33 | 1.000 | 5.433 | 0.022 | 0.119 | 1410.352 |
| 20 | 1048576 | CA_coordinate_ascent | s0 | 1.000 | 5.000 | 0.008 | 0.038 | 1374.547 |
| 20 | 1048576 | R32_random_plus_exact | s0 | 1.000 | 5.067 | 2.47e-04 | 0.001 | 1375.234 |

## Ladder stops

| ladder | last_ok | first_stop | outcome | not_executed |
|---|---|---|---|---|
| D:scoring_cost | 20 | — | complete | — |
| D:A4_exact_eig:s0 | 17 | 20 | TIMEOUT | — |
| D:A1_random:s0 | 20 | — | complete | — |
| D:A2_canonical:s0 | 20 | — | complete | — |
| D:R32_random_plus_exact:s0 | 20 | — | complete | — |
| D:CA_coordinate_ascent:s0 | 20 | — | complete | — |
| D:A6_learned:s31 | 20 | — | complete | — |
| D:A6_learned:s32 | 20 | — | complete | — |
| D:A6_learned:s33 | 20 | — | complete | — |
| D:A7_learned_plus_exact:s31 | 20 | — | complete | — |
| D:A7_learned_plus_exact:s32 | 20 | — | complete | — |
| D:A7_learned_plus_exact:s33 | 20 | — | complete | — |
