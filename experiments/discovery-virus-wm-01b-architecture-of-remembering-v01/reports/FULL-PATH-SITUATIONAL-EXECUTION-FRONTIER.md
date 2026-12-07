# Full-Path Situational Execution Frontier (`Stage B6 Economics`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Protocol:** `3` independent child processes (`101, 202, 303`) × `5` warmups × `30` interleaved repetitions (`90` obs/cell), single-threaded native CPU (`DVRVGEN2`).
- **Host Isolation Telemetry:** `PROVISIONAL_PARTIAL_ISOLATION` (median busy CPU `55.9%`; samples `[55.859375, 56.521532012195124, 40.652901785714285]`; target `<= 15.0%`; unrelated user processes not stopped per contract).
- **Exact Parity Check:** `19 / 19` workloads `0` output/fingerprint mismatches between `WM_FAST_E3_DR7_OFFLINE` and `WM_DIAG_ALL_HEADS_DR7_OFFLINE`.

## 1. `W1_shortrun` End-to-End Qualification Frontier (`<= 50/100 ms` Target, `<= 45/55 ms` Stretch)

| Arm | Family | `p50 (ms)` | `p95 (ms)` | `p99 (ms)` | Alloc Calls | Retained (B) | Orig `<=50/100` | Stretch `<=45/55` |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | :---: | :---: |
| `RV_E2_DR0_BASE` | `frozen_base` | 37.861 | 47.150 | 125.195 | 45157 | 0 | PASS | PASS |
| `RV_E3_DR0_BASE` | `frozen_base` | 37.319 | 43.601 | 62.074 | 45157 | 0 | PASS | PASS |
| `WM_FAST_E3_DR1_W3` | `exact_memory_operational` | 62.685 | 88.525 | 136.313 | 126526 | 4002002 | MISS | MISS |
| `WM_FAST_E3_DR7_CAUSAL` | `exact_memory_operational` | 65.249 | 83.151 | 109.994 | 132785 | 4002002 | MISS | MISS |
| `WM_FAST_E3_DR7_OFFLINE` | `exact_memory_operational` | 67.028 | 80.923 | 149.095 | 135120 | 4002002 | MISS | MISS |
| `WM_FAST_E3_AM3_D128_F32` | `associative_memory_operational` | 46.485 | 54.080 | 65.801 | 55732 | 4352 | PASS | MISS |
| `WM_FAST_E3_AM4_D512_F32` | `associative_memory_operational` | 56.834 | 70.283 | 122.134 | 55732 | 16640 | MISS | MISS |
| `WM_FAST_E3_AM6_EXACT_ASSOC` | `hybrid_exact_plus_assoc` | 85.098 | 99.715 | 122.180 | 169358 | 4018642 | MISS | MISS |
| `WM_DIAG_ALL_HEADS_DR7_OFFLINE` | `diagnostic_all_heads` | 266.933 | 321.258 | 351.916 | 1093116 | 11340610 | MISS | MISS |

## 2. Sub-Stage Profile (`WM_FAST_E3_DR7_OFFLINE` vs `WM_DIAG_ALL_HEADS`)

| Workload | Bytes | Cands | Base E3 | FastDoc | Acq `AQ0-7` | Reg W/R | Elig+BC1 | Reset | Diag Doc | Retained B |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `W1_shortrun` | 159398 | 13872 | 40.40 ms | 10.52 ms | 12.91 ms | 5.34/5.81 ms | 2.10 ms | 3.562 ms | 94.84 ms | 4002002 |
| `W10_nested_overlap_stress` | 159398 | 51231 | 18.21 ms | 38.04 ms | 47.43 ms | 10.51/5.63 ms | 7.05 ms | 9.634 ms | 274.73 ms | 4763964 |
| `NL_GUM_NEWS` | 10921 | 1508 | 2.34 ms | 1.34 ms | 1.46 ms | 0.17/0.16 ms | 0.09 ms | 0.069 ms | 10.89 ms | 161800 |
| `NL_LITBANK_NESTED` | 28887 | 2587 | 6.23 ms | 2.93 ms | 1.58 ms | 0.26/0.23 ms | 0.15 ms | 0.101 ms | 25.87 ms | 228560 |
| `WM_S1_DENSE_REPEATED_ENTITIES` | 65536 | 19460 | 9.28 ms | 9.63 ms | 29.08 ms | 8.00/6.22 ms | 3.15 ms | 5.590 ms | 90.92 ms | 4754118 |
| `WM_S2_COMPETING_SAME_SURFACE` | 49152 | 7046 | 6.67 ms | 3.80 ms | 8.34 ms | 2.50/1.75 ms | 0.77 ms | 1.230 ms | 29.53 ms | 2217991 |
| `WM_S3_LONG_RECURRENCE_GAPS` | 62079 | 1709 | 6.78 ms | 1.54 ms | 4.66 ms | 1.92/1.14 ms | 0.07 ms | 0.980 ms | 12.04 ms | 1866316 |
| `WM_S4_LONG_NATURAL_DISCOURSE` | 16207 | 1519 | 3.74 ms | 1.77 ms | 0.98 ms | 0.05/0.04 ms | 0.05 ms | 0.021 ms | 17.27 ms | 49402 |
| `WM_S5_CAPACITY_EXHAUSTION` | 25680 | 5888 | 2.92 ms | 3.16 ms | 5.21 ms | 1.81/0.41 ms | 0.39 ms | 0.165 ms | 19.89 ms | 590576 |

## 3. All `19` Workloads (`RV_E3_DR0` vs `DR7_OFFLINE` vs `AM3_D128` vs `DIAG_ON`)

| Workload | `RV_E3_DR0` p50/p95 | `DR1_W3` p50 | `DR7_CAUSAL` p50/p95 | `DR7_OFFLINE` p50/p95 | `AM3_D128` p50/p95 | `DIAG_DR7` p50 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `W0_mechanical_offsets` | 0.02/0.05 ms | 0.05 ms | 0.05/0.11 ms | 0.06/0.11 ms | 0.03/0.06 ms | 0.16 ms |
| `W1_shortrun` | 37.32/43.60 ms | 62.68 ms | 65.25/83.15 ms | 67.03/80.92 ms | 46.49/54.08 ms | 266.93 ms |
| `W2_diverse_1x` | 32.93/38.88 ms | 42.61 ms | 42.13/54.00 ms | 41.67/49.25 ms | 36.74/43.07 ms | 638.98 ms |
| `W7_ORIG_RUNON_25K` | 21.51/26.74 ms | 22.75 ms | 22.79/27.34 ms | 22.37/27.43 ms | 22.70/27.61 ms | 22.95 ms |
| `W7B_DV7_ENTITY_BEARING_32K` | 13.61/16.67 ms | 45.37 ms | 48.63/59.00 ms | 48.88/56.96 ms | 22.65/25.96 ms | 155.30 ms |
| `W7B_EK01_ENTITY_RUNON_25K` | 86.24/109.32 ms | 275.70 ms | 293.68/360.09 ms | 297.67/416.78 ms | 151.24/230.26 ms | 952.66 ms |
| `W9_entity_free_background` | 27.11/34.37 ms | 32.25 ms | 32.23/41.00 ms | 32.54/44.52 ms | 31.20/39.99 ms | 107.62 ms |
| `W10_nested_overlap_stress` | 47.43/53.86 ms | 113.04 ms | 116.02/146.70 ms | 115.42/131.50 ms | 70.19/78.61 ms | 508.43 ms |
| `NL_HIGH_DENSITY` | 14.98/18.25 ms | 29.26 ms | 28.96/39.68 ms | 29.05/34.70 ms | 20.48/25.42 ms | 474.69 ms |
| `NL_CROSSNER_TECH` | 9.18/10.39 ms | 15.93 ms | 15.67/17.95 ms | 15.83/17.18 ms | 11.69/13.24 ms | 148.57 ms |
| `NL_WNUT_UGC_LOWER` | 10.82/13.16 ms | 18.78 ms | 18.42/21.84 ms | 19.23/21.71 ms | 14.19/17.22 ms | 739.55 ms |
| `NL_GUM_NEWS` | 3.61/4.40 ms | 6.01 ms | 5.90/7.45 ms | 6.09/7.48 ms | 4.48/5.52 ms | 25.71 ms |
| `NL_LITBANK_NESTED` | 8.52/12.58 ms | 11.26 ms | 11.51/13.70 ms | 11.57/14.58 ms | 9.90/12.56 ms | 52.99 ms |
| `NL_ENTITY_FREE` | 8.87/9.91 ms | 11.31 ms | 11.16/12.66 ms | 10.94/12.26 ms | 9.60/11.07 ms | 47.01 ms |
| `WM_S1_DENSE_REPEATED_ENTITIES` | 16.00/18.65 ms | 52.35 ms | 55.45/62.67 ms | 56.61/67.13 ms | 26.52/28.45 ms | 228.23 ms |
| `WM_S2_COMPETING_SAME_SURFACE` | 9.83/11.18 ms | 22.15 ms | 23.84/26.81 ms | 23.76/28.39 ms | 13.42/15.09 ms | 66.65 ms |
| `WM_S3_LONG_RECURRENCE_GAPS` | 7.77/9.18 ms | 15.33 ms | 15.85/18.41 ms | 15.84/19.19 ms | 8.58/10.09 ms | 22.21 ms |
| `WM_S4_LONG_NATURAL_DISCOURSE` | 5.01/6.04 ms | 6.61 ms | 6.61/7.39 ms | 6.64/7.30 ms | 5.81/6.70 ms | 23.50 ms |
| `WM_S5_CAPACITY_EXHAUSTION` | 5.87/7.20 ms | 15.08 ms | 15.09/16.67 ms | 15.57/18.11 ms | 8.31/10.44 ms | 48.00 ms |
