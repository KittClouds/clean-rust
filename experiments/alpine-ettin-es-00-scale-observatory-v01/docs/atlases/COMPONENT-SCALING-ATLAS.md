# ES-00F Component scaling atlas

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

**Design.** m ∈ {2, 4, 8, 16, 32, 64} four-world components (admitted AE-04R pairwise components), territories C0 (separate budgets of 1,
additive), C1 (shared budget B ∈ {2, 3}, additive), C1×C2 (shared budget, multiplicative hybrid). Methods: local, explicit joint, factored
exact, frontier allocation, and Lagrangian relaxation (C1 only). Parity with the admitted pairwise code holds at m = 2.

**C0.** Local planning is exact and costs ≤ 16 ms up to m = 64. Joint coordination returns the same value and costs 11× more at m = 2 and
18,600× more at m = 4. It times out at m = 8. The provisional 38× AE-04R penalty is therefore not a constant. The penalty grows combinatorially
(4^m joint worlds), and a single ratio is not a scaling exponent.

**C1 / C1×C2.** Factored exact planning reaches m = 32 at B = 2 (65 s additive, 23 s multiplicative) and m = 8 at B = 3. Explicit joint planning
stops at m = 8. Frontier allocation matched the exact value at **every** measured point (regret 0, B2 m ≤ 32, B3 m ≤ 8) and costs ≤ 0.33 s at
m = 64. The Lagrangian upper bound is valid everywhere (0 false certificates; certified gap U − L ≤ 0.1). It costs 4–73 s, so it is
more expensive than the incumbent it certifies. Under the reduced 1024 MiB cap the multiplicative factored/joint ladders stopped on memory.
At 4096 MiB the same points reach the 120 s deadline instead (peaks 1.7–2.0 GiB).

**Reading.** Coordination imposes large unnecessary expenditure in the separable territory C0. Under a shared budget, local value frontiers
kept every distinction needed at the measured scales. No point was found where adaptive joint coordination earned its overhead. AE-04R's
corrected hybrid classification of the multiplicative territory is retained, not revised: the measured points do not contradict it.

---

## Component ladder

| objective | B | method | m | value | plan_s | memo | joint_worlds | parity_m2 | cell_peak_commit_mib |
|---|---|---|---|---|---|---|---|---|---|
| add | 1 | joint_C0 | 2 | 9/10 | 0.011 | 99 | 16 | yes | 13.594 |
| add | 1 | joint_C0 | 4 | 23/10 | 16.593 | 6237 | 256 | — | 90.793 |
| add | 1 | local_C0 | 2 | 9/10 | 9.61e-04 | — | — | yes | 14.000 |
| add | 1 | local_C0 | 4 | 23/10 | 8.91e-04 | — | — | — | 13.258 |
| add | 1 | local_C0 | 8 | 47/10 | 0.002 | — | — | — | 13.652 |
| add | 1 | local_C0 | 16 | 197/20 | 0.006 | — | — | — | 13.586 |
| add | 1 | local_C0 | 32 | 413/20 | 0.009 | — | — | — | 13.559 |
| add | 1 | local_C0 | 64 | 208/5 | 0.016 | — | — | — | 13.559 |
| add | 2 | factored_shared | 2 | 5/4 | 0.012 | 155 | — | yes | 14.078 |
| add | 2 | factored_shared | 4 | 9/4 | 0.056 | 499 | — | — | 13.688 |
| add | 2 | factored_shared | 8 | 15/4 | 0.501 | 2292 | — | — | 20.113 |
| add | 2 | factored_shared | 16 | 34/5 | 5.594 | 8920 | — | — | 65.465 |
| add | 2 | factored_shared | 32 | 57/4 | 64.771 | 34744 | — | — | 408.965 |
| add | 2 | frontier_shared | 2 | 5/4 | 0.010 | — | — | yes | 14.031 |
| add | 2 | frontier_shared | 4 | 9/4 | 0.009 | — | — | — | 13.402 |
| add | 2 | frontier_shared | 8 | 15/4 | 0.020 | — | — | — | 13.387 |
| add | 2 | frontier_shared | 16 | 34/5 | 0.028 | — | — | — | 13.273 |
| add | 2 | frontier_shared | 32 | 57/4 | 0.053 | — | — | — | 13.461 |
| add | 2 | frontier_shared | 64 | 27 | 0.106 | — | — | — | 13.570 |
| add | 2 | joint_shared | 2 | 5/4 | 0.022 | 155 | 16 | yes | 13.953 |
| add | 2 | joint_shared | 4 | 9/4 | 1.180 | 499 | 256 | — | 23.473 |
| add | 2 | lagrangian_shared | 2 | 5/4 | 4.473 | — | — | — | 13.906 |
| add | 2 | lagrangian_shared | 4 | 9/4 | 4.253 | — | — | — | 13.480 |
| add | 2 | lagrangian_shared | 8 | 15/4 | 17.731 | — | — | — | 13.543 |
| add | 2 | lagrangian_shared | 16 | 69/10 | 19.924 | — | — | — | 13.215 |
| add | 2 | lagrangian_shared | 32 | 57/4 | 37.573 | — | — | — | 13.516 |
| add | 2 | lagrangian_shared | 64 | 27 | 72.621 | — | — | — | 13.453 |
| add | 3 | factored_shared | 2 | 7/5 | 0.077 | 725 | — | yes | 15.043 |
| add | 3 | factored_shared | 4 | 5/2 | 0.700 | 4604 | — | — | 20.961 |
| add | 3 | factored_shared | 8 | 81/20 | 20.246 | 48839 | — | — | 174.605 |
| add | 3 | frontier_shared | 2 | 7/5 | 0.014 | — | — | yes | 13.535 |
| add | 3 | frontier_shared | 4 | 5/2 | 0.050 | — | — | — | 13.598 |
| add | 3 | frontier_shared | 8 | 81/20 | 0.078 | — | — | — | 13.453 |
| add | 3 | frontier_shared | 16 | 29/4 | 0.099 | — | — | — | 13.734 |
| add | 3 | frontier_shared | 32 | 59/4 | 0.179 | — | — | — | 14.008 |
| add | 3 | frontier_shared | 64 | 55/2 | 0.330 | — | — | — | 14.273 |
| add | 3 | joint_shared | 2 | 7/5 | 0.132 | 725 | 16 | yes | 15.012 |
| add | 3 | joint_shared | 4 | 5/2 | 15.247 | 4604 | 256 | — | 96.078 |
| add | 3 | lagrangian_shared | 2 | 29/20 | 4.000 | — | — | — | 13.910 |
| add | 3 | lagrangian_shared | 4 | 51/20 | 4.104 | — | — | — | 13.586 |
| add | 3 | lagrangian_shared | 8 | 81/20 | 17.905 | — | — | — | 13.395 |
| add | 3 | lagrangian_shared | 16 | 73/10 | 20.029 | — | — | — | 13.414 |
| add | 3 | lagrangian_shared | 32 | 59/4 | 36.188 | — | — | — | 13.352 |
| add | 3 | lagrangian_shared | 64 | 55/2 | 72.473 | — | — | — | 13.242 |
| mult | 2 | factored_shared | 2 | 1/4 | 0.009 | 155 | — | yes | 13.605 |
| mult | 2 | factored_shared | 4 | 1/16 | 0.053 | 499 | — | — | 13.273 |
| mult | 2 | factored_shared | 8 | 1/1024 | 0.382 | 2292 | — | — | 20.180 |
| mult | 2 | factored_shared | 16 | 1/4194304 | 2.672 | 8920 | — | — | 65.574 |
| mult | 2 | factored_shared | 32 | 1/2199023255552 | 22.760 | 34744 | — | — | 409.754 |
| mult | 2 | frontier_shared | 2 | 1/4 | 0.004 | — | — | yes | 14.293 |
| mult | 2 | frontier_shared | 4 | 1/16 | 0.005 | — | — | — | 13.441 |
| mult | 2 | frontier_shared | 8 | 1/1024 | 0.017 | — | — | — | 13.457 |
| mult | 2 | frontier_shared | 16 | 1/4194304 | 0.024 | — | — | — | 13.355 |
| mult | 2 | frontier_shared | 32 | 1/2199023255552 | 0.056 | — | — | — | 13.496 |
| mult | 2 | frontier_shared | 64 | 1/77371252455336267181195264 | 0.087 | — | — | — | 13.328 |
| mult | 2 | joint_shared | 2 | 1/4 | 0.021 | 155 | 16 | yes | 13.984 |
| mult | 2 | joint_shared | 4 | 1/16 | 0.838 | 499 | 256 | — | 23.516 |
| mult | 3 | factored_shared | 2 | 2/5 | 0.060 | 725 | — | yes | 15.004 |
| mult | 3 | factored_shared | 4 | 1/10 | 0.580 | 4604 | — | — | 21.176 |
| mult | 3 | factored_shared | 8 | 1/640 | 11.919 | 48839 | — | — | 174.625 |
| mult | 3 | frontier_shared | 2 | 2/5 | 0.012 | — | — | yes | 14.164 |
| mult | 3 | frontier_shared | 4 | 1/10 | 0.020 | — | — | — | 13.527 |
| mult | 3 | frontier_shared | 8 | 1/640 | 0.051 | — | — | — | 13.383 |
| mult | 3 | frontier_shared | 16 | 1/2097152 | 0.077 | — | — | — | 13.512 |
| mult | 3 | frontier_shared | 32 | 1/1099511627776 | 0.152 | — | — | — | 14.285 |
| mult | 3 | frontier_shared | 64 | 1/38685626227668133590597632 | 0.304 | — | — | — | 14.301 |
| mult | 3 | joint_shared | 2 | 2/5 | 0.106 | 725 | 16 | yes | 15.441 |
| mult | 3 | joint_shared | 4 | 1/10 | 9.902 | 4604 | 256 | — | 95.863 |

## C0 coordination penalty (separate budgets of 1)

| m | local_s | joint_s | equal | ratio_joint_over_local |
|---|---|---|---|---|
| 2 | 9.61e-04 | 0.011 | yes | 11.363 |
| 4 | 8.91e-04 | 16.593 | yes | 18612.554 |
| 8 | 0.002 | — | — | — |
| 16 | 0.006 | — | — | — |
| 32 | 0.009 | — | — | — |
| 64 | 0.016 | — | — | — |

## Bounds

| objective | B | m | exact_source | V | L_frontier | U_lagrangian | L_le_V | U_ge_V | frontier_regret | bound_gap_U_minus_V | certified_gap_U_minus_L | factored_equals_joint |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| add | 2 | 2 | joint | 1.250 | 1.250 | 1.250 | yes | yes | 0.000 | 0.000 | 0.000 | yes |
| add | 2 | 4 | joint | 2.250 | 2.250 | 2.250 | yes | yes | 0.000 | 0.000 | 0.000 | yes |
| add | 2 | 8 | factored | 3.750 | 3.750 | 3.750 | yes | yes | 0.000 | 0.000 | 0.000 | — |
| add | 2 | 16 | factored | 6.800 | 6.800 | 6.900 | yes | yes | 0.000 | 0.100 | 0.100 | — |
| add | 2 | 32 | factored | 14.250 | 14.250 | 14.250 | yes | yes | 0.000 | 0.000 | 0.000 | — |
| add | 2 | 64 | — | — | 27.000 | 27.000 | — | — | — | — | 0.000 | — |
| add | 3 | 2 | joint | 1.400 | 1.400 | 1.450 | yes | yes | 0.000 | 0.050 | 0.050 | yes |
| add | 3 | 4 | joint | 2.500 | 2.500 | 2.550 | yes | yes | 0.000 | 0.050 | 0.050 | yes |
| add | 3 | 8 | factored | 4.050 | 4.050 | 4.050 | yes | yes | 0.000 | 0.000 | 0.000 | — |
| add | 3 | 16 | — | — | 7.250 | 7.300 | — | — | — | — | 0.050 | — |
| add | 3 | 32 | — | — | 14.750 | 14.750 | — | — | — | — | 0.000 | — |
| add | 3 | 64 | — | — | 27.500 | 27.500 | — | — | — | — | 0.000 | — |
| mult | 2 | 2 | joint | 0.250 | 0.250 | — | yes | — | 0.000 | — | — | yes |
| mult | 2 | 4 | joint | 0.062 | 0.062 | — | yes | — | 0.000 | — | — | yes |
| mult | 2 | 8 | factored | 9.77e-04 | 9.77e-04 | — | yes | — | 0.000 | — | — | — |
| mult | 2 | 16 | factored | 2.38e-07 | 2.38e-07 | — | yes | — | 0.000 | — | — | — |
| mult | 2 | 32 | factored | 4.55e-13 | 4.55e-13 | — | yes | — | 0.000 | — | — | — |
| mult | 3 | 2 | joint | 0.400 | 0.400 | — | yes | — | 0.000 | — | — | yes |
| mult | 3 | 4 | joint | 0.100 | 0.100 | — | yes | — | 0.000 | — | — | yes |
| mult | 3 | 8 | factored | 0.002 | 0.002 | — | yes | — | 0.000 | — | — | — |

False certificates: 0

## Ladder stops

| ladder | last_ok | first_stop | outcome | not_executed |
|---|---|---|---|---|
| F:C0:local_C0 | 64 | — | complete | — |
| F:C0:joint_C0 | 4 | 8 | TIMEOUT | 16,32,64 |
| F:C1:frontier_shared:B2 | 64 | — | complete | — |
| F:C1:frontier_shared:B3 | 64 | — | complete | — |
| F:C1:factored_shared:B2 | 32 | 64 | TIMEOUT | — |
| F:C1:factored_shared:B3 | 8 | 16 | TIMEOUT | 32,64 |
| F:C1:joint_shared:B2 | 4 | 8 | TIMEOUT | 16,32,64 |
| F:C1:joint_shared:B3 | 4 | 8 | TIMEOUT | 16,32,64 |
| F:C1:lagrangian_shared:B2 | 64 | — | complete | — |
| F:C1:lagrangian_shared:B3 | 64 | — | complete | — |
| F:C1xC2:frontier_shared:B2 | 64 | — | complete | — |
| F:C1xC2:frontier_shared:B3 | 64 | — | complete | — |
| F:C1xC2:factored_shared:B2 | 32 | 64 | RESOURCE_STOP | — |
| F:C1xC2:factored_shared:B3 | 8 | 16 | RESOURCE_STOP | 32,64 |
| F:C1xC2:joint_shared:B2 | 4 | 8 | RESOURCE_STOP | 16,32,64 |
| F:C1xC2:joint_shared:B3 | 4 | 8 | RESOURCE_STOP | 16,32,64 |
