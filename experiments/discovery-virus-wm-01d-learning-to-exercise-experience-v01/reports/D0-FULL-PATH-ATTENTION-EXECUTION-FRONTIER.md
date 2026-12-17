# Full-Path Attention Execution Frontier (`Stage C6 Physical Economics`)

- **Campaign:** `discovery-virus-wm-01d-learning-to-exercise-experience-v01`
- **Protocol:** `3` independent child processes (`101, 202, 303`) × `5` warmups × `30` interleaved measured repetitions (`90` obs/cell), single-threaded native CPU (`DVRVGEN2`), `24` workloads (`19` Phase B + `5` Phase C stress `WC_S1..WC_S5`) × `10` arms.
- **Host Isolation Telemetry:** `PROVISIONAL_PARTIAL_ISOLATION` (median busy CPU `54.0%`; per-process samples `[47.203947368421055, 53.98954116059379, 64.24992978134993]`; target `<= 15.0%`; unrelated user processes untouched per Section 20.4).
- **Exact Parity Check:** `24 / 24` workloads `0` output/fingerprint mismatches (`RV_E2 == RV_E3`, `C1_DD3_CAP3_AT1_AT2 == PB_FAST_E3_DR7` in both Offline & Causal).

## 1. `W1_shortrun` End-to-End Qualification Frontier (`<= 50/100 ms` Target, `<= 45/55 ms` Stretch)

| Arm | Family | `p50 (ms)` | `p95 (ms)` | `p99 (ms)` | `max (ms)` | Alloc Calls | Retained (B) | Orig `<=50/100` | Stretch `<=45/55` |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: | :---: |
| `RV_E2_DR0_BASE` | `frozen_base` | 39.110 | 43.713 | 53.137 | 71.056 | 45157 | 0 | PASS | PASS |
| `RV_E3_DR0_BASE` | `frozen_base` | 38.293 | 46.448 | 53.275 | 59.320 | 45157 | 0 | PASS | PASS |
| `PB_FAST_E3_DR7_OFFLINE` | `phase_b_eager_reference` | 69.933 | 97.604 | 141.811 | 311.379 | 135671 | 4002002 | MISS | MISS |
| `C1_DD3_CAP3_AT1_AT2_OFFLINE` | `c1_zero_copy_exact_parity` | 49.021 | 67.571 | 90.957 | 95.377 | 45157 | 925274 | PASS | MISS |
| `C1_DD3_CAP3_AT1_AT2_CAUSAL` | `c1_zero_copy_exact_parity` | 46.248 | 56.489 | 66.471 | 137.660 | 45157 | 925274 | PASS | MISS |
| `C1_DD2_AQ0_AT1_AT2_OFFLINE` | `c1_zero_copy_narrow_policy` | 40.705 | 48.405 | 60.278 | 141.631 | 45157 | 925274 | PASS | PASS |
| `C1_DD4_AQ027_AT1_AT2_OFFLINE` | `c1_zero_copy_narrow_policy` | 40.650 | 52.723 | 58.817 | 58.820 | 45157 | 925274 | PASS | PASS |
| `C3_AT7_COMPOSITE_OFFLINE` | `c3_attention_controller_4gate` | 70.486 | 107.896 | 158.125 | 206.029 | 154512 | 3989746 | MISS | MISS |
| `C5_AM3_D128_F32_OFFLINE` | `c5_associative_pareto` | 48.078 | 61.889 | 67.020 | 145.384 | 55732 | 4352 | PASS | MISS |
| `C5_AM4_D512_F32_OFFLINE` | `c5_associative_pareto` | 60.848 | 75.007 | 84.979 | 85.623 | 55732 | 16640 | MISS | MISS |

## 2. Zero-Copy `DD1` + `DD3_CAP3_AT1_AT2` Sub-Stage Profile (`FastDoc + Reset < 2.0 ms` Target)

| Workload | Cands | Base E3 | FastDoc | IndexBuild | LazyAcq+Read | Elig+BC1 | Reset | `FastDoc+Reset` | `<2ms` | `AT2/AT1` Exits | Fanout `p50/p95/max` | Arena (B) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: | ---: | ---: | ---: |
| `W1_shortrun` | 1210 | 37.78 ms | 0.728 ms | 5.65 ms | 4.66 ms | 0.24 ms | 0.0039 ms | **0.733 ms** | PASS | `375/101` | `30/69/69` | 851978 |
| `W10_nested_overlap_stress` | 1423 | 45.61 ms | 0.000 ms | 19.41 ms | 46.36 ms | 0.59 ms | 0.0007 ms | **0.001 ms** | PASS | `0/0` | `63/63/63` | 1059728 |
| `NL_GUM_NEWS` | 150 | 3.27 ms | 0.044 ms | 0.75 ms | 0.05 ms | 0.02 ms | 0.0011 ms | **0.046 ms** | PASS | `81/28` | `4/12/16` | 1059728 |
| `NL_LITBANK_NESTED` | 149 | 8.54 ms | 0.029 ms | 0.79 ms | 0.03 ms | 0.02 ms | 0.0007 ms | **0.030 ms** | PASS | `88/12` | `8/26/40` | 1059728 |
| `WM_S1_DENSE_REPEATED_ENTITIES` | 1431 | 16.74 ms | 0.049 ms | 8.71 ms | 14.94 ms | 0.49 ms | 0.0008 ms | **0.050 ms** | PASS | `286/1` | `60/60/60` | 1078056 |
| `WC_S1_CAP_BOUNDARY_48_576` | 161 | 1.17 ms | 0.000 ms | 0.61 ms | 0.01 ms | 0.01 ms | 0.0005 ms | **0.001 ms** | PASS | `159/0` | `43/43/43` | 1078056 |
| `WC_S2_REPEATED_MENTION_FANOUT` | 1134 | 11.64 ms | 0.645 ms | 4.86 ms | 7.32 ms | 0.27 ms | 0.0007 ms | **0.645 ms** | PASS | `190/189` | `60/60/60` | 1078056 |
| `WC_S3_CONFLICTING_BINDINGS_COMPETING` | 553 | 6.78 ms | 0.000 ms | 1.52 ms | 0.59 ms | 0.07 ms | 0.0003 ms | **0.001 ms** | PASS | `415/0` | `60/60/60` | 1078056 |
| `WC_S4_SPARSE_INTERVENTION_HIGH_CONF` | 960 | 5.22 ms | 0.098 ms | 1.98 ms | 2.50 ms | 0.11 ms | 0.0003 ms | **0.098 ms** | PASS | `634/0` | `60/60/60` | 1078056 |
| `WC_S5_STRICT_CAUSAL_PREFIX_STREAM` | 24 | 1.32 ms | 0.000 ms | 0.25 ms | 0.01 ms | 0.00 ms | 0.0001 ms | **0.000 ms** | PASS | `12/0` | `24/26/26` | 1078056 |

## 3. All `24` Workloads (`RV_E3` vs Phase B `DR7` vs `C1_DD3` vs `C1_DD4` vs `C3_AT7` vs `AM3_D128`)

| Workload | `RV_E3` p50/p95 | `PB_DR7` p50/p95 | `C1_DD3_OFF` p50/p95 | `C1_DD3_CAU` p50/p95 | `C1_DD4` p50/p95 | `C3_AT7` p50/p95 | `AM3_D128` p50/p95 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `W0_mechanical_offsets` | 0.02/0.05 ms | 0.06/0.12 ms | 0.03/0.08 ms | 0.03/0.07 ms | 0.02/0.05 ms | 0.03/0.08 ms | 0.03/0.06 ms |
| `W1_shortrun` | 38.29/46.45 ms | 69.93/97.60 ms | 49.02/67.57 ms | 46.25/56.49 ms | 40.65/52.72 ms | 70.49/107.90 ms | 48.08/61.89 ms |
| `W2_diverse_1x` | 31.16/35.81 ms | 41.66/48.60 ms | 36.92/42.67 ms | 36.93/43.78 ms | 31.68/37.97 ms | 36.35/40.51 ms | 35.90/47.29 ms |
| `W7_ORIG_RUNON_25K` | 22.50/61.27 ms | 23.39/68.56 ms | 23.35/60.86 ms | 22.51/70.07 ms | 22.42/58.90 ms | 23.67/54.49 ms | 23.07/67.00 ms |
| `W7B_DV7_ENTITY_BEARING_32K` | 13.86/22.05 ms | 50.04/81.58 ms | 35.26/45.53 ms | 22.48/31.57 ms | 19.38/27.38 ms | 53.34/85.99 ms | 22.96/46.66 ms |
| `W7B_EK01_ENTITY_RUNON_25K` | 75.89/119.02 ms | 279.88/383.41 ms | 448.94/598.30 ms | 156.65/186.49 ms | 174.87/240.05 ms | 298.26/381.16 ms | 145.14/176.91 ms |
| `W9_entity_free_background` | 25.48/31.39 ms | 32.67/37.77 ms | 28.02/39.53 ms | 27.86/34.57 ms | 25.63/32.86 ms | 30.33/38.50 ms | 30.33/37.86 ms |
| `W10_nested_overlap_stress` | 48.31/54.49 ms | 125.38/162.70 ms | 117.97/166.23 ms | 83.75/97.35 ms | 79.13/90.36 ms | 113.61/130.59 ms | 73.54/85.31 ms |
| `NL_HIGH_DENSITY` | 14.39/17.46 ms | 29.55/33.47 ms | 19.00/22.45 ms | 19.06/21.52 ms | 15.53/18.23 ms | 25.06/28.83 ms | 20.52/23.77 ms |
| `NL_CROSSNER_TECH` | 9.08/11.02 ms | 15.48/18.95 ms | 11.44/15.91 ms | 11.39/17.04 ms | 9.13/12.30 ms | 13.22/16.49 ms | 11.46/15.05 ms |
| `NL_WNUT_UGC_LOWER` | 10.45/13.48 ms | 18.67/25.18 ms | 13.49/17.47 ms | 13.34/16.82 ms | 10.84/14.14 ms | 16.26/20.19 ms | 14.34/16.90 ms |
| `NL_GUM_NEWS` | 3.40/4.14 ms | 5.79/7.26 ms | 4.28/5.32 ms | 4.22/5.32 ms | 3.67/4.83 ms | 5.08/5.96 ms | 4.19/5.23 ms |
| `NL_LITBANK_NESTED` | 7.58/10.49 ms | 10.75/13.54 ms | 8.30/12.61 ms | 8.50/13.07 ms | 7.99/10.48 ms | 10.21/12.54 ms | 9.23/11.11 ms |
| `NL_ENTITY_FREE` | 7.75/9.80 ms | 10.30/12.38 ms | 8.86/11.39 ms | 8.84/10.93 ms | 7.87/9.87 ms | 9.57/10.85 ms | 9.08/11.01 ms |
| `WM_S1_DENSE_REPEATED_ENTITIES` | 13.98/17.77 ms | 54.92/63.60 ms | 37.26/43.74 ms | 25.07/31.24 ms | 21.56/26.94 ms | 53.18/65.66 ms | 25.53/30.39 ms |
| `WM_S2_COMPETING_SAME_SURFACE` | 8.50/11.19 ms | 23.25/27.04 ms | 14.00/17.91 ms | 11.93/15.34 ms | 10.59/12.91 ms | 24.15/28.77 ms | 12.87/15.89 ms |
| `WM_S3_LONG_RECURRENCE_GAPS` | 6.76/9.88 ms | 14.37/21.47 ms | 7.01/10.43 ms | 7.05/15.82 ms | 6.87/10.57 ms | 14.52/21.80 ms | 7.47/13.68 ms |
| `WM_S4_LONG_NATURAL_DISCOURSE` | 4.42/5.77 ms | 6.04/7.64 ms | 5.11/6.29 ms | 4.97/6.37 ms | 4.45/5.76 ms | 5.46/6.61 ms | 5.40/6.45 ms |
| `WM_S5_CAPACITY_EXHAUSTION` | 5.81/9.35 ms | 14.87/31.66 ms | 9.00/22.40 ms | 8.73/11.63 ms | 6.10/9.44 ms | 11.85/17.35 ms | 8.34/11.76 ms |
| `WC_S1_CAP_BOUNDARY_48_576` | 1.09/1.37 ms | 3.85/5.85 ms | 1.60/2.07 ms | 1.71/2.02 ms | 1.12/1.40 ms | 2.70/3.40 ms | 1.65/2.16 ms |
| `WC_S2_REPEATED_MENTION_FANOUT` | 12.24/15.42 ms | 36.44/44.69 ms | 25.66/31.87 ms | 19.15/23.27 ms | 16.39/20.78 ms | 35.38/43.40 ms | 19.33/26.88 ms |
| `WC_S3_CONFLICTING_BINDINGS_COMPETING` | 7.78/10.30 ms | 19.31/23.65 ms | 10.09/12.63 ms | 10.02/12.44 ms | 8.18/10.47 ms | 17.95/20.91 ms | 11.05/13.46 ms |
| `WC_S4_SPARSE_INTERVENTION_HIGH_CONF` | 6.63/8.09 ms | 27.60/36.56 ms | 12.69/15.66 ms | 10.39/12.79 ms | 8.12/9.73 ms | 26.16/32.40 ms | 11.49/14.15 ms |
| `WC_S5_STRICT_CAUSAL_PREFIX_STREAM` | 1.68/2.08 ms | 3.22/3.83 ms | 2.08/2.67 ms | 2.08/2.59 ms | 1.74/2.15 ms | 2.17/2.65 ms | 2.03/2.36 ms |
