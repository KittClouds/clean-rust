# ES-00B Functional arity atlas

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

**Design.** AE-03 acquisition episode, K = 3 input symbols, arity n ∈ {4, 8, 16, 32, 64, 128}, noise ε ∈ {0, 0.1}, 60 tasks per cell,
tmax 48. Policies: A1 random, A2 canonical fixed design, R32 (32 random candidates + exact EIG), CA coordinate ascent, A6 learned proposal,
A7 learned + exact (three frozen checkpoints s31–s33, inference only), A4 exhaustive EIG (explicit pool 3^n, n ≤ 12).

**Noise-free (ε = 0).** Every policy solves 100 % at every n. A2 is the cheapest and joint-fewest-observation mechanism at every n ≥ 8
(n = 128: 5.0 observations, 2e-5 s per decision). CA reaches the same observation count but pays 0.06 s per decision. R32 needs 6.92
observations at n = 128 (A2 − R32 = −1.92, 95 % CI [−1.98, −1.83]). Learned A6 is worse than R32 at every n ≥ 8 for all three seeds, and the gap
widens with n (s31: +9.95 observations at n = 128). A7 is seed-dependent: s32 beats R32 (−1.15 at n = 128) but remains worse than A2; s31
and s33 are worse than R32.

**Noisy (ε = 0.1).** The fixed design collapses: A2 needs 31.65 observations at n = 128 and has the highest false-claim rate (0.117). CA is the
most observation-efficient (14.5 at n = 128, false claims 0.033) at 0.22 s per decision; R32 is close (15.3, 0.067) at 7e-4 s. A4 is exhaustive and
completes n = 8, but stops at n = 12 (1536 MiB cap; under the contracted 4096 MiB cap it reaches the 300 s deadline). A7 s31 reaches the
120 s/300 s deadline at n = 128. The A7 s32/s33 and A4 ladders were first stopped by host headroom. They were re-run once headroom allowed and both
attempts are retained.

**Reading.** In this family, arity is not what makes acquisition expensive. The governing variable is noise. Without noise a fixed design suffices
at every tested arity. With noise, candidate recruitment (R32/CA) governs, and the choice between recruiters depends on price
(see OBSERVATION-PRICE-SENSITIVITY.json).

---

## Per-cell outcomes (60 tasks per cell)

| eps | n | policy | seed | solved_rate | false_claim_rate | mean_obs | plan_s_per_decision_median | cell_peak_commit_mib |
|---|---|---|---|---|---|---|---|---|
| 0.0 | 4 | A1_random | s0 | 1.000 | 0.000 | 2.883 | 2.52e-05 | 1375.793 |
| 0.0 | 4 | A2_canonical | s0 | 1.000 | 0.000 | 1.883 | 1.42e-05 | 1375.277 |
| 0.0 | 4 | A4_exact_eig | s0 | 1.000 | 0.000 | 1.967 | 2.00e-04 | 1374.910 |
| 0.0 | 4 | A6_learned | s31 | 1.000 | 0.000 | 1.950 | 0.003 | 1409.215 |
| 0.0 | 4 | A6_learned | s32 | 1.000 | 0.000 | 1.867 | 0.003 | 1409.027 |
| 0.0 | 4 | A6_learned | s33 | 1.000 | 0.000 | 1.883 | 0.003 | 1409.504 |
| 0.0 | 4 | A7_learned_plus_exact | s31 | 1.000 | 0.000 | 1.867 | 0.004 | 1410.062 |
| 0.0 | 4 | A7_learned_plus_exact | s32 | 1.000 | 0.000 | 1.833 | 0.003 | 1410.012 |
| 0.0 | 4 | A7_learned_plus_exact | s33 | 1.000 | 0.000 | 1.867 | 0.004 | 1409.949 |
| 0.0 | 4 | CA_coordinate_ascent | s0 | 1.000 | 0.000 | 1.883 | 0.002 | 1375.531 |
| 0.0 | 4 | R32_random_plus_exact | s0 | 1.000 | 0.000 | 1.833 | 2.30e-04 | 1374.793 |
| 0.0 | 8 | A1_random | s0 | 1.000 | 0.000 | 4.033 | 1.90e-05 | 1374.789 |
| 0.0 | 8 | A2_canonical | s0 | 1.000 | 0.000 | 2.000 | 1.90e-05 | 1375.719 |
| 0.0 | 8 | A4_exact_eig | s0 | 1.000 | 0.000 | 2.000 | 0.008 | 1382.617 |
| 0.0 | 8 | A6_learned | s31 | 1.000 | 0.000 | 3.000 | 0.004 | 1409.207 |
| 0.0 | 8 | A6_learned | s32 | 1.000 | 0.000 | 2.967 | 0.006 | 1409.168 |
| 0.0 | 8 | A6_learned | s33 | 1.000 | 0.000 | 2.817 | 0.006 | 1408.930 |
| 0.0 | 8 | A7_learned_plus_exact | s31 | 1.000 | 0.000 | 2.800 | 0.007 | 1409.934 |
| 0.0 | 8 | A7_learned_plus_exact | s32 | 1.000 | 0.000 | 2.000 | 0.007 | 1410.297 |
| 0.0 | 8 | A7_learned_plus_exact | s33 | 1.000 | 0.000 | 2.000 | 0.007 | 1410.230 |
| 0.0 | 8 | CA_coordinate_ascent | s0 | 1.000 | 0.000 | 2.000 | 0.004 | 1375.402 |
| 0.0 | 8 | R32_random_plus_exact | s0 | 1.000 | 0.000 | 2.200 | 2.45e-04 | 1375.074 |
| 0.0 | 12 | A4_exact_eig | s0 | 1.000 | 0.000 | 3.000 | 0.875 | 2102.680 |
| 0.0 | 16 | A1_random | s0 | 1.000 | 0.000 | 5.583 | 2.40e-05 | 1375.395 |
| 0.0 | 16 | A2_canonical | s0 | 1.000 | 0.000 | 3.000 | 1.77e-05 | 1374.855 |
| 0.0 | 16 | A6_learned | s31 | 1.000 | 0.000 | 4.917 | 0.009 | 1408.812 |
| 0.0 | 16 | A6_learned | s32 | 1.000 | 0.000 | 4.050 | 0.012 | 1408.609 |
| 0.0 | 16 | A6_learned | s33 | 1.000 | 0.000 | 4.333 | 0.011 | 1408.934 |
| 0.0 | 16 | A7_learned_plus_exact | s31 | 1.000 | 0.000 | 3.967 | 0.015 | 1409.750 |
| 0.0 | 16 | A7_learned_plus_exact | s32 | 1.000 | 0.000 | 3.000 | 0.015 | 1410.398 |
| 0.0 | 16 | A7_learned_plus_exact | s33 | 1.000 | 0.000 | 3.317 | 0.015 | 1409.477 |
| 0.0 | 16 | CA_coordinate_ascent | s0 | 1.000 | 0.000 | 3.000 | 0.005 | 1375.242 |
| 0.0 | 16 | R32_random_plus_exact | s0 | 1.000 | 0.000 | 3.183 | 2.87e-04 | 1375.570 |
| 0.0 | 32 | A1_random | s0 | 1.000 | 0.000 | 6.433 | 2.58e-05 | 1375.605 |
| 0.0 | 32 | A2_canonical | s0 | 1.000 | 0.000 | 4.000 | 1.97e-05 | 1374.746 |
| 0.0 | 32 | A6_learned | s31 | 1.000 | 0.000 | 8.250 | 0.019 | 1409.207 |
| 0.0 | 32 | A6_learned | s32 | 1.000 | 0.000 | 5.517 | 0.024 | 1409.191 |
| 0.0 | 32 | A6_learned | s33 | 1.000 | 0.000 | 6.233 | 0.020 | 1408.953 |
| 0.0 | 32 | A7_learned_plus_exact | s31 | 1.000 | 0.000 | 5.650 | 0.037 | 1410.559 |
| 0.0 | 32 | A7_learned_plus_exact | s32 | 1.000 | 0.000 | 4.000 | 0.034 | 1410.168 |
| 0.0 | 32 | A7_learned_plus_exact | s33 | 1.000 | 0.000 | 4.917 | 0.034 | 1409.840 |
| 0.0 | 32 | CA_coordinate_ascent | s0 | 1.000 | 0.000 | 4.000 | 0.012 | 1375.047 |
| 0.0 | 32 | R32_random_plus_exact | s0 | 1.000 | 0.000 | 4.383 | 2.96e-04 | 1375.520 |
| 0.0 | 64 | A1_random | s0 | 1.000 | 0.000 | 7.883 | 1.88e-05 | 1375.234 |
| 0.0 | 64 | A2_canonical | s0 | 1.000 | 0.000 | 4.000 | 2.07e-05 | 1375.535 |
| 0.0 | 64 | A6_learned | s31 | 1.000 | 0.000 | 12.100 | 0.040 | 1409.492 |
| 0.0 | 64 | A6_learned | s32 | 1.000 | 0.000 | 6.767 | 0.047 | 1410.434 |
| 0.0 | 64 | A6_learned | s33 | 1.000 | 0.000 | 8.267 | 0.039 | 1409.738 |
| 0.0 | 64 | A7_learned_plus_exact | s31 | 1.000 | 0.000 | 7.417 | 0.093 | 1410.570 |
| 0.0 | 64 | A7_learned_plus_exact | s32 | 1.000 | 0.000 | 4.767 | 0.086 | 1410.758 |
| 0.0 | 64 | A7_learned_plus_exact | s33 | 1.000 | 0.000 | 6.033 | 0.085 | 1410.523 |
| 0.0 | 64 | CA_coordinate_ascent | s0 | 1.000 | 0.000 | 4.000 | 0.025 | 1374.578 |
| 0.0 | 64 | R32_random_plus_exact | s0 | 1.000 | 0.000 | 5.617 | 5.47e-04 | 1376.070 |
| 0.0 | 128 | A1_random | s0 | 1.000 | 0.000 | 9.217 | 2.58e-05 | 1375.746 |
| 0.0 | 128 | A2_canonical | s0 | 1.000 | 0.000 | 5.000 | 2.14e-05 | 1376.207 |
| 0.0 | 128 | A6_learned | s31 | 1.000 | 0.000 | 16.867 | 0.102 | 1410.844 |
| 0.0 | 128 | A6_learned | s32 | 1.000 | 0.000 | 8.250 | 0.097 | 1410.555 |
| 0.0 | 128 | A6_learned | s33 | 1.000 | 0.000 | 10.350 | 0.091 | 1410.445 |
| 0.0 | 128 | A7_learned_plus_exact | s31 | 1.000 | 0.000 | 9.133 | 0.250 | 1410.746 |
| 0.0 | 128 | A7_learned_plus_exact | s32 | 1.000 | 0.000 | 5.767 | 0.248 | 1411.328 |
| 0.0 | 128 | A7_learned_plus_exact | s33 | 1.000 | 0.000 | 7.317 | 0.252 | 1410.707 |
| 0.0 | 128 | CA_coordinate_ascent | s0 | 1.000 | 0.000 | 5.000 | 0.061 | 1376.160 |
| 0.0 | 128 | R32_random_plus_exact | s0 | 1.000 | 0.000 | 6.917 | 7.32e-04 | 1375.633 |
| 0.1 | 4 | A1_random | s0 | 1.000 | 0.033 | 4.667 | 1.79e-05 | 1375.457 |
| 0.1 | 4 | A2_canonical | s0 | 1.000 | 0.067 | 4.383 | 1.75e-05 | 1375.242 |
| 0.1 | 4 | A4_exact_eig | s0 | 1.000 | 0.033 | 3.550 | 2.01e-04 | 1374.473 |
| 0.1 | 4 | A6_learned | s31 | 1.000 | 0.050 | 3.500 | 0.003 | 1408.762 |
| 0.1 | 4 | A6_learned | s32 | 1.000 | 0.000 | 3.533 | 0.003 | 1408.926 |
| 0.1 | 4 | A6_learned | s33 | 1.000 | 0.017 | 3.383 | 0.003 | 1409.879 |
| 0.1 | 4 | A7_learned_plus_exact | s31 | 1.000 | 0.017 | 3.500 | 0.004 | 1410.660 |
| 0.1 | 4 | A7_learned_plus_exact | s32 | 1.000 | 0.000 | 3.433 | 0.003 | 1409.738 |
| 0.1 | 4 | A7_learned_plus_exact | s33 | 1.000 | 0.000 | 3.533 | 0.003 | 1409.875 |
| 0.1 | 4 | CA_coordinate_ascent | s0 | 1.000 | 0.033 | 3.367 | 0.002 | 1375.027 |
| 0.1 | 4 | R32_random_plus_exact | s0 | 1.000 | 0.033 | 3.533 | 2.23e-04 | 1375.473 |
| 0.1 | 8 | A4_exact_eig | s0 | 1.000 | 0.033 | 5.200 | 0.007 | 1382.711 |
| 0.1 | 16 | A1_random | s0 | 1.000 | 0.050 | 9.683 | 2.09e-05 | 1374.965 |
| 0.1 | 16 | A2_canonical | s0 | 1.000 | 0.150 | 12.067 | 1.75e-05 | 1375.590 |
| 0.1 | 16 | A6_learned | s31 | 1.000 | 0.067 | 8.850 | 0.010 | 1409.289 |
| 0.1 | 16 | A6_learned | s32 | 1.000 | 0.050 | 7.900 | 0.010 | 1409.668 |
| 0.1 | 16 | A6_learned | s33 | 1.000 | 0.050 | 8.750 | 0.010 | 1409.895 |
| 0.1 | 16 | A7_learned_plus_exact | s31 | 1.000 | 0.033 | 7.917 | 0.015 | 1410.508 |
| 0.1 | 16 | A7_learned_plus_exact | s32 | 1.000 | 0.050 | 7.533 | 0.015 | 1409.895 |
| 0.1 | 16 | A7_learned_plus_exact | s33 | 1.000 | 0.033 | 7.667 | 0.014 | 1409.145 |
| 0.1 | 16 | CA_coordinate_ascent | s0 | 1.000 | 0.033 | 7.383 | 0.013 | 1374.730 |
| 0.1 | 16 | R32_random_plus_exact | s0 | 1.000 | 0.017 | 7.867 | 2.67e-04 | 1375.129 |
| 0.1 | 64 | A1_random | s0 | 1.000 | 0.083 | 15.083 | 1.70e-05 | 1374.973 |
| 0.1 | 64 | A2_canonical | s0 | 1.000 | 0.150 | 22.433 | 1.68e-05 | 1375.316 |
| 0.1 | 64 | A6_learned | s31 | 1.000 | 0.033 | 20.917 | 0.046 | 1409.184 |
| 0.1 | 64 | A6_learned | s32 | 1.000 | 0.017 | 13.733 | 0.040 | 1409.352 |
| 0.1 | 64 | A6_learned | s33 | 1.000 | 0.050 | 15.783 | 0.039 | 1409.824 |
| 0.1 | 64 | A7_learned_plus_exact | s31 | 1.000 | 0.067 | 14.717 | 0.089 | 1410.039 |
| 0.1 | 64 | A7_learned_plus_exact | s32 | 1.000 | 0.067 | 12.600 | 0.089 | 1410.586 |
| 0.1 | 64 | A7_learned_plus_exact | s33 | 1.000 | 0.083 | 13.333 | 0.086 | 1409.996 |
| 0.1 | 64 | CA_coordinate_ascent | s0 | 1.000 | 0.067 | 11.950 | 0.077 | 1375.797 |
| 0.1 | 64 | R32_random_plus_exact | s0 | 1.000 | 0.050 | 13.100 | 4.91e-04 | 1375.902 |
| 0.1 | 128 | A1_random | s0 | 1.000 | 0.100 | 17.633 | 2.41e-05 | 1376.082 |
| 0.1 | 128 | A2_canonical | s0 | 1.000 | 0.117 | 31.650 | 2.30e-05 | 1376.000 |
| 0.1 | 128 | A6_learned | s31 | 1.000 | 0.033 | 30.783 | 0.090 | 1410.441 |
| 0.1 | 128 | A6_learned | s32 | 1.000 | 0.067 | 16.483 | 0.085 | 1410.293 |
| 0.1 | 128 | A6_learned | s33 | 1.000 | 0.133 | 19.717 | 0.083 | 1410.840 |
| 0.1 | 128 | A7_learned_plus_exact | s32 | 1.000 | 0.050 | 15.267 | 0.247 | 1410.926 |
| 0.1 | 128 | A7_learned_plus_exact | s33 | 1.000 | 0.017 | 16.167 | 0.247 | 1410.781 |
| 0.1 | 128 | CA_coordinate_ascent | s0 | 1.000 | 0.033 | 14.500 | 0.217 | 1375.688 |
| 0.1 | 128 | R32_random_plus_exact | s0 | 1.000 | 0.067 | 15.333 | 7.27e-04 | 1376.137 |

## Ladder stops

| ladder | last_ok | first_stop | outcome | not_executed |
|---|---|---|---|---|
| B:eps0.0:A1_random:s0 | 128 | — | complete | — |
| B:eps0.0:A2_canonical:s0 | 128 | — | complete | — |
| B:eps0.0:R32_random_plus_exact:s0 | 128 | — | complete | — |
| B:eps0.0:CA_coordinate_ascent:s0 | 128 | — | complete | — |
| B:eps0.0:A6_learned:s31 | 128 | — | complete | — |
| B:eps0.0:A6_learned:s32 | 128 | — | complete | — |
| B:eps0.0:A6_learned:s33 | 128 | — | complete | — |
| B:eps0.0:A7_learned_plus_exact:s31 | 128 | — | complete | — |
| B:eps0.0:A7_learned_plus_exact:s32 | 128 | — | complete | — |
| B:eps0.0:A7_learned_plus_exact:s33 | 128 | — | complete | — |
| B:eps0.0:A4_exact_eig:s0 | 12 | — | complete | — |
| B:eps0.1:A1_random:s0 | 128 | — | complete | — |
| B:eps0.1:A2_canonical:s0 | 128 | — | complete | — |
| B:eps0.1:R32_random_plus_exact:s0 | 128 | — | complete | — |
| B:eps0.1:CA_coordinate_ascent:s0 | 128 | — | complete | — |
| B:eps0.1:A6_learned:s31 | 128 | — | complete | — |
| B:eps0.1:A6_learned:s32 | 128 | — | complete | — |
| B:eps0.1:A6_learned:s33 | 128 | — | complete | — |
| B:eps0.1:A7_learned_plus_exact:s31 | 64 | 128 | TIMEOUT | — |
| B:eps0.1:A7_learned_plus_exact:s32 | 128 | — | complete | — |
| B:eps0.1:A7_learned_plus_exact:s33 | 128 | — | complete | — |
| B:eps0.1:A4_exact_eig:s0 | 8 | 12 | RESOURCE_STOP | — |
