# ES-00E Planning-horizon atlas

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

**Design.** AE-04 planners on M = 8 equiprobable worlds, A ∈ {4, 8, 16} actions (mixed reliability), horizon h ∈ {1, 2, 3, 4, 8, 16} (h ≤ A),
5 instances per cell. P0 greedy, P1 receding with exact depth-2, P2 unmemoised exact DP, P3 receding depth-1, P4 memoised exact DP,
P5 compiled canonical belief table. The independent AE-04 policy enumerator re-derives P4 on the smallest points (V8: 4 checks, 0 mismatches).

**Exact foresight.** P4 is exact and affordable to A = 8, h = 8 (0.25 s) and to A = 16, h = 4 (2.2 s). It crosses 1 s between h = 3 and h = 4 at
A = 16. At A = 16, h = 8 it stops: RESOURCE_STOP at the reduced 1024 MiB cap, and TIMEOUT (120 s, 1.3 GiB) at the contracted 4096 MiB cap.
Memoization delays the boundary. Unmemoised P2 takes 16.5 s at A16 h4 (P4: 2.2 s), and P2 times out already at A8 h8, where P4 needs 0.25 s.
P5 compilation has a ~0.6 s floor at A = 8 and times out at A = 16 even for h = 1.

**Bounded planning.** P0/P1/P3 complete to h = 16. Where an exact reference exists, their regret is 0 at h ≤ 2. It peaks at h = 3
(mean P0 0.18, P1 0.085 at A16; max 0.275 at A8) and falls again at h = 4 and 8. Regret is not monotone in h. Beyond A16 h4 no exact
reference completed, so regret is **unknown**, and no bounded planner is labelled exact there.

**Reading.** Exact foresight does not buy value at h ≤ 2, and buys ≤ 0.18 expected accuracy at h = 3–4. Its cost rises from milliseconds to
seconds over the same interval and then exceeds the deadline. The economically relevant frontier is A16 between h = 4 and h = 8.

---

## Planning horizon (M = 8 worlds, 5 instances per cell)

| A | h | planner | plan_s_median | expanded_edges_median | memo_entries_median | table_entries_median | nominal_unmerged_tree | regret_mean | regret_max | regret_reference | cell_peak_commit_mib |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 4 | 1 | P0 | 4.18e-04 | 10.000 | — | — | 8 | 0.000 | 0.000 | P4 exact | 502.375 |
| 4 | 1 | P1 | 3.82e-04 | 10.000 | — | — | 8 | 0.000 | 0.000 | P4 exact | 502.562 |
| 4 | 1 | P2 | 3.30e-04 | 8.000 | — | — | 8 | 0.000 | 0.000 | P4 exact | 502.605 |
| 4 | 1 | P3 | 3.73e-04 | 10.000 | — | — | 8 | 0.000 | 0.000 | P4 exact | 502.512 |
| 4 | 1 | P4 | 3.56e-04 | 8.000 | 9.000 | — | 8 | 0.000 | 0.000 | P4 exact | 502.117 |
| 4 | 1 | P5 | 0.001 | 10.000 | — | 9.000 | 8 | 0.000 | 0.000 | P4 exact | 502.160 |
| 4 | 2 | P0 | 7.75e-04 | 26.000 | — | — | 64 | 0.000 | 0.000 | P4 exact | 502.266 |
| 4 | 2 | P1 | 0.002 | 74.000 | — | — | 64 | 0.000 | 0.000 | P4 exact | 502.117 |
| 4 | 2 | P2 | 0.002 | 56.000 | — | — | 64 | 0.000 | 0.000 | P4 exact | 502.156 |
| 4 | 2 | P3 | 8.55e-04 | 26.000 | — | — | 64 | 0.000 | 0.000 | P4 exact | 502.211 |
| 4 | 2 | P4 | 0.002 | 56.000 | 33.000 | — | 64 | 0.000 | 0.000 | P4 exact | 502.293 |
| 4 | 2 | P5 | 0.003 | 62.000 | — | 33.000 | 64 | 0.000 | 0.000 | P4 exact | 503.195 |
| 4 | 3 | P0 | 0.001 | 48.000 | — | — | 512 | 0.039 | 0.125 | P4 exact | 502.102 |
| 4 | 3 | P1 | 0.003 | 142.000 | — | — | 512 | 0.018 | 0.090 | P4 exact | 502.496 |
| 4 | 3 | P2 | 0.005 | 236.000 | — | — | 512 | 0.000 | 0.000 | P4 exact | 502.090 |
| 4 | 3 | P3 | 0.001 | 46.000 | — | — | 512 | 0.039 | 0.125 | P4 exact | 501.855 |
| 4 | 3 | P4 | 0.004 | 146.000 | 63.000 | — | 512 | 0.000 | 0.000 | P4 exact | 502.277 |
| 4 | 3 | P5 | 0.005 | 154.000 | — | 51.000 | 512 | 0.000 | 0.000 | P4 exact | 503.406 |
| 4 | 4 | P0 | 0.002 | 71.000 | — | — | 4096 | 0.000 | 0.000 | P4 exact | 501.992 |
| 4 | 4 | P1 | 0.004 | 179.000 | — | — | 4096 | 0.000 | 0.000 | P4 exact | 502.320 |
| 4 | 4 | P2 | 0.010 | 510.000 | — | — | 4096 | 0.000 | 0.000 | P4 exact | 502.352 |
| 4 | 4 | P3 | 0.001 | 47.000 | — | — | 4096 | 0.002 | 0.008 | P4 exact | 502.086 |
| 4 | 4 | P4 | 0.005 | 185.000 | 70.000 | — | 4096 | 0.000 | 0.000 | P4 exact | 502.988 |
| 4 | 4 | P5 | 0.007 | 188.000 | — | 56.000 | 4096 | 0.000 | 0.000 | P4 exact | 503.156 |
| 8 | 1 | P0 | 7.73e-04 | 18.000 | — | — | 16 | 0.000 | 0.000 | P4 exact | 502.223 |
| 8 | 1 | P1 | 7.61e-04 | 18.000 | — | — | 16 | 0.000 | 0.000 | P4 exact | 502.633 |
| 8 | 1 | P2 | 6.80e-04 | 16.000 | — | — | 16 | 0.000 | 0.000 | P4 exact | 502.320 |
| 8 | 1 | P3 | 7.88e-04 | 18.000 | — | — | 16 | 0.000 | 0.000 | P4 exact | 502.305 |
| 8 | 1 | P4 | 7.44e-04 | 16.000 | 17.000 | — | 16 | 0.000 | 0.000 | P4 exact | 502.227 |
| 8 | 1 | P5 | 0.587 | 18.000 | — | 17.000 | 16 | 0.000 | 0.000 | P4 exact | 503.156 |
| 8 | 2 | P0 | 0.002 | 49.000 | — | — | 256 | 0.000 | 0.000 | P4 exact | 502.129 |
| 8 | 2 | P1 | 0.008 | 268.000 | — | — | 256 | 0.000 | 0.000 | P4 exact | 502.086 |
| 8 | 2 | P2 | 0.008 | 236.000 | — | — | 256 | 0.000 | 0.000 | P4 exact | 502.238 |
| 8 | 2 | P3 | 0.001 | 49.000 | — | — | 256 | 0.000 | 0.000 | P4 exact | 502.547 |
| 8 | 2 | P4 | 0.008 | 236.000 | 126.000 | — | 256 | 0.000 | 0.000 | P4 exact | 503.500 |
| 8 | 2 | P5 | 0.591 | 242.000 | — | 117.000 | 256 | 0.000 | 0.000 | P4 exact | 503.109 |
| 8 | 3 | P0 | 0.003 | 101.000 | — | — | 4096 | 0.130 | 0.275 | P4 exact | 501.852 |
| 8 | 3 | P1 | 0.015 | 634.000 | — | — | 4096 | 0.060 | 0.200 | P4 exact | 502.484 |
| 8 | 3 | P2 | 0.069 | 2824.000 | — | — | 4096 | 0.000 | 0.000 | P4 exact | 501.832 |
| 8 | 3 | P3 | 0.002 | 98.000 | — | — | 4096 | 0.130 | 0.275 | P4 exact | 502.141 |
| 8 | 3 | P4 | 0.041 | 1531.000 | 548.000 | — | 4096 | 0.000 | 0.000 | P4 exact | 504.867 |
| 8 | 3 | P5 | 0.647 | 1438.000 | — | 449.000 | 4096 | 0.000 | 0.000 | P4 exact | 506.227 |
| 8 | 4 | P0 | 0.003 | 177.000 | — | — | 65536 | 0.049 | 0.125 | P4 exact | 502.516 |
| 8 | 4 | P1 | 0.023 | 1013.000 | — | — | 65536 | 0.003 | 0.008 | P4 exact | 502.246 |
| 8 | 4 | P2 | 0.460 | 24650.000 | — | — | 65536 | 0.000 | 0.000 | P4 exact | 502.430 |
| 8 | 4 | P3 | 0.003 | 138.000 | — | — | 65536 | 0.049 | 0.125 | P4 exact | 502.188 |
| 8 | 4 | P4 | 0.114 | 5085.000 | 1369.000 | — | 65536 | 0.000 | 0.000 | P4 exact | 508.422 |
| 8 | 4 | P5 | 0.735 | 4398.000 | — | 1025.000 | 65536 | 0.000 | 0.000 | P4 exact | 509.254 |
| 8 | 8 | P0 | 0.008 | 749.000 | — | — | 4294967296 | 0.000 | 0.000 | P4 exact | 502.121 |
| 8 | 8 | P1 | 0.031 | 2463.000 | — | — | 4294967296 | 0.000 | 0.000 | P4 exact | 502.340 |
| 8 | 8 | P3 | 0.003 | 161.000 | — | — | 4294967296 | 0.011 | 0.036 | P4 exact | 501.770 |
| 8 | 8 | P4 | 0.246 | 17591.000 | 3253.000 | — | 4294967296 | 0.000 | 0.000 | P4 exact | 519.133 |
| 8 | 8 | P5 | 0.935 | 12029.000 | — | 1926.000 | 4294967296 | 0.000 | 0.000 | P4 exact | 513.023 |
| 16 | 1 | P0 | 0.002 | 34.000 | — | — | 32 | 0.000 | 0.000 | P4 exact | 502.109 |
| 16 | 1 | P1 | 0.001 | 34.000 | — | — | 32 | 0.000 | 0.000 | P4 exact | 502.125 |
| 16 | 1 | P2 | 0.001 | 32.000 | — | — | 32 | 0.000 | 0.000 | P4 exact | 502.289 |
| 16 | 1 | P3 | 0.001 | 34.000 | — | — | 32 | 0.000 | 0.000 | P4 exact | 501.965 |
| 16 | 1 | P4 | 0.001 | 32.000 | 33.000 | — | 32 | 0.000 | 0.000 | P4 exact | 502.078 |
| 16 | 2 | P0 | 0.003 | 94.000 | — | — | 1024 | 0.000 | 0.000 | P4 exact | 502.336 |
| 16 | 2 | P1 | 0.032 | 1028.000 | — | — | 1024 | 0.000 | 0.000 | P4 exact | 502.273 |
| 16 | 2 | P2 | 0.032 | 966.000 | — | — | 1024 | 0.000 | 0.000 | P4 exact | 501.672 |
| 16 | 2 | P3 | 0.003 | 94.000 | — | — | 1024 | 0.000 | 0.000 | P4 exact | 502.156 |
| 16 | 2 | P4 | 0.031 | 966.000 | 500.000 | — | 1024 | 0.000 | 0.000 | P4 exact | 505.387 |
| 16 | 3 | P0 | 0.005 | 203.000 | — | — | 32768 | 0.180 | 0.250 | P4 exact | 502.270 |
| 16 | 3 | P1 | 0.063 | 2699.000 | — | — | 32768 | 0.085 | 0.125 | P4 exact | 501.953 |
| 16 | 3 | P2 | 0.906 | 26556.000 | — | — | 32768 | 0.000 | 0.000 | P4 exact | 502.156 |
| 16 | 3 | P3 | 0.004 | 201.000 | — | — | 32768 | 0.165 | 0.250 | P4 exact | 502.469 |
| 16 | 3 | P4 | 0.466 | 13767.000 | 4656.000 | — | 32768 | 0.000 | 0.000 | P4 exact | 530.934 |
| 16 | 4 | P0 | 0.007 | 377.000 | — | — | 1048576 | 0.050 | 0.125 | P4 exact | 502.246 |
| 16 | 4 | P1 | 0.083 | 4675.000 | — | — | 1048576 | 0.000 | 0.000 | P4 exact | 502.371 |
| 16 | 4 | P2 | 16.541 | 5.71e+05 | — | — | 1048576 | 0.000 | 0.000 | P4 exact | 502.145 |
| 16 | 4 | P3 | 0.005 | 287.000 | — | — | 1048576 | 0.050 | 0.125 | P4 exact | 502.543 |
| 16 | 4 | P4 | 2.221 | 1.02e+05 | 24919.000 | — | 1048576 | 0.000 | 0.000 | P4 exact | 565.961 |
| 16 | 8 | P0 | 0.047 | 4235.000 | — | — | 1099511627776 | — | — | unavailable (no exact reference at this point) | 502.344 |
| 16 | 8 | P1 | 0.444 | 30614.000 | — | — | 1099511627776 | — | — | unavailable (no exact reference at this point) | 502.598 |
| 16 | 8 | P3 | 0.006 | 375.000 | — | — | 1099511627776 | — | — | unavailable (no exact reference at this point) | 502.484 |
| 16 | 16 | P0 | 0.494 | 49207.000 | — | — | 1208925819614629174706176 | — | — | unavailable (no exact reference at this point) | 502.305 |
| 16 | 16 | P1 | 0.642 | 50201.000 | — | — | 1208925819614629174706176 | — | — | unavailable (no exact reference at this point) | 502.324 |
| 16 | 16 | P3 | 0.006 | 375.000 | — | — | 1208925819614629174706176 | — | — | unavailable (no exact reference at this point) | 502.121 |

## Ladder stops

| ladder | last_ok | first_stop | outcome | not_executed |
|---|---|---|---|---|
| E:A4:P0 | 4 | — | complete | — |
| E:A4:P3 | 4 | — | complete | — |
| E:A4:P1 | 4 | — | complete | — |
| E:A4:P4 | 4 | — | complete | — |
| E:A4:P5 | 4 | — | complete | — |
| E:A4:P2 | 4 | — | complete | — |
| E:A8:P0 | 8 | — | complete | — |
| E:A8:P3 | 8 | — | complete | — |
| E:A8:P1 | 8 | — | complete | — |
| E:A8:P4 | 8 | — | complete | — |
| E:A8:P5 | 8 | — | complete | — |
| E:A8:P2 | 4 | 8 | TIMEOUT | — |
| E:A16:P0 | 16 | — | complete | — |
| E:A16:P3 | 16 | — | complete | — |
| E:A16:P1 | 16 | — | complete | — |
| E:A16:P4 | 4 | 8 | RESOURCE_STOP | 16 |
| E:A16:P5 | — | 1 | TIMEOUT | 2,3,4,8,16 |
| E:A16:P2 | 4 | 8 | TIMEOUT | 16 |
