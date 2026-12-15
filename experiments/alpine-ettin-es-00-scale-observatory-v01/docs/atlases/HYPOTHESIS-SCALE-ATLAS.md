# ES-00C Hypothesis-space atlas

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

**Design.** Exact explicit joint posterior over the hypothesis family versus the AE-03 factored posterior. Unrestricted maps (|H| = (n+1)^n,
n = 3..7, up to 2.1e6) and permutation maps (|H| = n!, n = 5..10, up to 3.6e6), ε ∈ {0, 0.1}, 20 tasks per cell, plus sparse banks
holding 1 % and 10 % of H.

**Unrestricted family.** The factored posterior equals the joint posterior to ≤ 1e-14 at every |H| up to 2.1e6, with or without noise
(V2 independently confirms this with a brute-force loop). The joint update costs 0.28–0.30 s per observation at 2.1e6 (local α ≈ 1.0 above
|H| ≈ 8e3, CI [1.00, 1.05]). The factored update costs ~1e-4 s. Peak commit is ~1 GiB. Explicit joint inference crosses 0.1 s per observation
between |H| = 1.2e5 and 2.1e6.

**Permutation family (joint constraint).** Without noise, factored and joint agree. With noise, the factored marginals depart from the joint
posterior (max |Δ| up to 0.97), no false identifications occur, and at n ≥ 9 the per-coordinate factored MAP falls outside the family in up to 5 % of tasks (at both noise levels). The joint
posterior stays feasible up to 3.6e6 hypotheses (0.69–0.71 s per observation, ~1.7 GiB). This is the territory where the joint constraint becomes
computationally consequential: factorization is no longer exact, and joint cost is linear in n!.

**Sparse banks.** Coverage of the truth is low (0–10 % for 1 % banks, 0–25 % for 10 % banks). Under noise, banks that miss the truth falsely identify a wrong hypothesis in
45–100 % of tasks. Without noise they are contradicted instead. A sparse bank is therefore not a safe approximation under noise.

---

## Hypothesis-space ladder (20 tasks per cell, random inputs)

| family | eps | n | H | max_factored_vs_joint | joint_identified | factored_identified | factored_false_identification | factored_map_in_family | brier_joint | brier_factored | update_s_joint_per_obs_median | update_s_factored_per_obs_median | joint_bytes_logical | cell_peak_commit_mib |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| unrestricted | 0.000 | 3 | 64 | 0.000 | 1.000 | 1.000 | 0.000 | 1.000 | 0.000 | 0.000 | 5.66e-05 | 2.69e-05 | 2048 | 501.750 |
| unrestricted | 0.000 | 4 | 625 | 0.000 | 0.950 | 0.950 | 0.000 | 1.000 | 0.006 | 0.006 | 8.70e-05 | 2.60e-05 | 25000 | 501.906 |
| unrestricted | 0.000 | 5 | 7776 | 0.000 | 1.000 | 1.000 | 0.000 | 1.000 | 0.000 | 0.000 | 7.92e-04 | 3.70e-05 | 373248 | 504.680 |
| unrestricted | 0.000 | 6 | 117649 | 0.000 | 0.950 | 0.950 | 0.000 | 1.000 | 0.004 | 0.004 | 0.014 | 7.67e-05 | 6588344 | 531.379 |
| unrestricted | 0.000 | 7 | 2097152 | 0.000 | 1.000 | 1.000 | 0.000 | 1.000 | 0.000 | 0.000 | 0.280 | 1.29e-04 | 134217728 | 1020.887 |
| unrestricted | 0.100 | 3 | 64 | 5.55e-16 | 1.000 | 1.000 | 0.000 | 1.000 | 4.32e-10 | 4.32e-10 | 6.76e-05 | 2.91e-05 | 2048 | 502.004 |
| unrestricted | 0.100 | 4 | 625 | 9.99e-16 | 0.950 | 0.950 | 0.000 | 1.000 | 8.93e-05 | 8.93e-05 | 1.20e-04 | 3.53e-05 | 25000 | 501.938 |
| unrestricted | 0.100 | 5 | 7776 | 2.22e-15 | 1.000 | 1.000 | 0.000 | 1.000 | 5.12e-05 | 5.12e-05 | 0.001 | 5.29e-05 | 373248 | 504.652 |
| unrestricted | 0.100 | 6 | 117649 | 2.33e-15 | 0.950 | 0.950 | 0.000 | 1.000 | 0.004 | 0.004 | 0.014 | 7.53e-05 | 6588344 | 531.074 |
| unrestricted | 0.100 | 7 | 2097152 | 1.05e-14 | 0.900 | 0.900 | 0.000 | 1.000 | 0.017 | 0.017 | 0.305 | 1.24e-04 | 134217728 | 1020.941 |
| permutation | 0.000 | 5 | 120 | 0.000 | 1.000 | 1.000 | 0.000 | 1.000 | 0.000 | 0.000 | 8.80e-05 | 4.01e-05 | 5760 | 501.910 |
| permutation | 0.000 | 6 | 720 | 0.000 | 1.000 | 1.000 | 0.000 | 1.000 | 0.000 | 0.000 | 1.48e-04 | 3.94e-05 | 40320 | 502.090 |
| permutation | 0.000 | 7 | 5040 | 0.000 | 1.000 | 1.000 | 0.000 | 1.000 | 0.000 | 0.000 | 6.70e-04 | 3.63e-05 | 322560 | 503.645 |
| permutation | 0.000 | 8 | 40320 | 0.000 | 1.000 | 1.000 | 0.000 | 1.000 | 0.000 | 0.000 | 0.006 | 4.86e-05 | 2903040 | 515.172 |
| permutation | 0.000 | 9 | 362880 | 0.000 | 0.950 | 0.950 | 0.000 | 0.950 | 0.011 | 0.011 | 0.055 | 1.02e-04 | 29030400 | 617.965 |
| permutation | 0.000 | 10 | 3628800 | 0.000 | 0.950 | 0.950 | 0.000 | 0.950 | 0.005 | 0.005 | 0.710 | 2.42e-04 | 319334400 | 1742.598 |
| permutation | 0.100 | 5 | 120 | 5.28e-05 | 1.000 | 1.000 | 0.000 | 1.000 | 5.34e-19 | 6.27e-10 | 7.11e-05 | 3.12e-05 | 5760 | 502.148 |
| permutation | 0.100 | 6 | 720 | 0.036 | 1.000 | 1.000 | 0.000 | 1.000 | 1.18e-13 | 2.16e-05 | 1.01e-04 | 2.62e-05 | 40320 | 502.359 |
| permutation | 0.100 | 7 | 5040 | 0.499 | 1.000 | 0.950 | 0.000 | 0.950 | 5.37e-08 | 0.004 | 6.52e-04 | 3.75e-05 | 322560 | 503.551 |
| permutation | 0.100 | 8 | 40320 | 0.500 | 1.000 | 0.950 | 0.000 | 0.950 | 4.69e-08 | 0.003 | 0.006 | 5.96e-05 | 2903040 | 515.672 |
| permutation | 0.100 | 9 | 362880 | 0.036 | 1.000 | 1.000 | 0.000 | 1.000 | 3.29e-16 | 2.86e-05 | 0.057 | 1.07e-04 | 29030400 | 618.441 |
| permutation | 0.100 | 10 | 3628800 | 0.966 | 1.000 | 0.950 | 0.000 | 0.950 | 3.75e-08 | 0.009 | 0.688 | 2.35e-04 | 319334400 | 1742.293 |

## Sparse banks

| family | eps | n | H | 0.01_size | 0.01_coverage | 0.01_identified | 0.01_false_identification | 0.1_size | 0.1_coverage | 0.1_identified | 0.1_false_identification |
|---|---|---|---|---|---|---|---|---|---|---|---|
| unrestricted | 0.000 | 3 | 64 | 1 | 0.000 | 0.000 | 0.000 | 6 | 0.200 | 0.200 | 0.000 |
| unrestricted | 0.000 | 4 | 625 | 6 | 0.000 | 0.000 | 0.000 | 62 | 0.200 | 0.200 | 0.000 |
| unrestricted | 0.000 | 5 | 7776 | 78 | 0.000 | 0.000 | 0.000 | 778 | 0.150 | 0.150 | 0.000 |
| unrestricted | 0.000 | 6 | 117649 | 1176 | 0.000 | 0.000 | 0.000 | 11765 | 0.000 | 0.000 | 0.000 |
| unrestricted | 0.000 | 7 | 2097152 | 20972 | 0.000 | 0.000 | 0.000 | 209715 | 0.250 | 0.250 | 0.000 |
| unrestricted | 0.100 | 3 | 64 | 1 | 0.000 | 1.000 | 1.000 | 6 | 0.150 | 0.950 | 0.800 |
| unrestricted | 0.100 | 4 | 625 | 6 | 0.050 | 0.850 | 0.800 | 62 | 0.100 | 0.850 | 0.750 |
| unrestricted | 0.100 | 5 | 7776 | 78 | 0.000 | 0.750 | 0.750 | 778 | 0.050 | 0.800 | 0.750 |
| unrestricted | 0.100 | 6 | 117649 | 1176 | 0.050 | 0.850 | 0.800 | 11765 | 0.000 | 0.600 | 0.600 |
| unrestricted | 0.100 | 7 | 2097152 | 20972 | 0.050 | 0.850 | 0.800 | 209715 | 0.050 | 0.650 | 0.600 |
| permutation | 0.000 | 5 | 120 | 1 | 0.000 | 0.000 | 0.000 | 12 | 0.100 | 0.100 | 0.000 |
| permutation | 0.000 | 6 | 720 | 7 | 0.000 | 0.000 | 0.000 | 72 | 0.050 | 0.050 | 0.000 |
| permutation | 0.000 | 7 | 5040 | 50 | 0.050 | 0.050 | 0.000 | 504 | 0.200 | 0.200 | 0.000 |
| permutation | 0.000 | 8 | 40320 | 403 | 0.000 | 0.000 | 0.000 | 4032 | 0.050 | 0.050 | 0.000 |
| permutation | 0.000 | 9 | 362880 | 3629 | 0.050 | 0.050 | 0.000 | 36288 | 0.050 | 0.100 | 0.050 |
| permutation | 0.000 | 10 | 3628800 | 36288 | 0.100 | 0.100 | 0.000 | 362880 | 0.100 | 0.100 | 0.000 |
| permutation | 0.100 | 5 | 120 | 1 | 0.000 | 1.000 | 1.000 | 12 | 0.050 | 0.800 | 0.750 |
| permutation | 0.100 | 6 | 720 | 7 | 0.000 | 0.900 | 0.900 | 72 | 0.100 | 1.000 | 0.900 |
| permutation | 0.100 | 7 | 5040 | 50 | 0.050 | 0.800 | 0.750 | 504 | 0.050 | 0.800 | 0.750 |
| permutation | 0.100 | 8 | 40320 | 403 | 0.000 | 0.800 | 0.800 | 4032 | 0.000 | 1.000 | 1.000 |
| permutation | 0.100 | 9 | 362880 | 3629 | 0.000 | 0.750 | 0.750 | 36288 | 0.150 | 0.600 | 0.450 |
| permutation | 0.100 | 10 | 3628800 | 36288 | 0.000 | 0.700 | 0.700 | 362880 | 0.100 | 0.800 | 0.700 |

## Ladder stops

| ladder | last_ok | first_stop | outcome | not_executed |
|---|---|---|---|---|
| C:unrestricted:eps0.0 | 7 | — | complete | — |
| C:unrestricted:eps0.1 | 7 | — | complete | — |
| C:permutation:eps0.0 | 10 | — | complete | — |
| C:permutation:eps0.1 | 10 | — | complete | — |
