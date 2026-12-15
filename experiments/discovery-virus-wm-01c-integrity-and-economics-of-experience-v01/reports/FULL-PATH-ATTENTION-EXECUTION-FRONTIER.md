# Full-Path Attention Execution Frontier (`Stage C6 Physical Economics`)

- **Campaign:** `discovery-virus-wm-01c-integrity-and-economics-of-experience-v01`
- **Protocol:** `3` independent child processes (`101, 202, 303`) × `5` warmups × `30` interleaved measured repetitions (`90` obs/cell), single-threaded native CPU (`DVRVGEN2`), `24` workloads (`19` Phase B + `5` Phase C stress `WC_S1..WC_S5`) × `10` arms.
- **Host Isolation Telemetry:** `PROVISIONAL_PARTIAL_ISOLATION` (median busy CPU `24.4%`; per-process samples `[12.179487179487179, 37.5, 24.424342105263158]`; target `<= 15.0%`; unrelated user processes untouched per Section 20.4).
- **Exact Parity Check:** `24 / 24` workloads `0` output/fingerprint mismatches (`RV_E2 == RV_E3`, `C1_DD3_CAP3_AT1_AT2 == PB_FAST_E3_DR7` in both Offline & Causal).

## 1. `W1_shortrun` End-to-End Qualification Frontier (`<= 50/100 ms` Target, `<= 45/55 ms` Stretch)

| Arm | Family | `p50 (ms)` | `p95 (ms)` | `p99 (ms)` | `max (ms)` | Alloc Calls | Retained (B) | Orig `<=50/100` | Stretch `<=45/55` |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: | :---: |
| `RV_E2_DR0_BASE` | `frozen_base` | 31.494 | 36.840 | 38.615 | 44.421 | 45157 | 0 | PASS | PASS |
| `RV_E3_DR0_BASE` | `frozen_base` | 30.246 | 39.341 | 39.912 | 41.573 | 45157 | 0 | PASS | PASS |
| `PB_FAST_E3_DR7_OFFLINE` | `phase_b_eager_reference` | 54.481 | 66.178 | 68.422 | 68.598 | 135120 | 4002002 | MISS | MISS |
| `C1_DD3_CAP3_AT1_AT2_OFFLINE` | `c1_zero_copy_exact_parity` | 37.385 | 46.821 | 49.202 | 49.446 | 45157 | 925274 | PASS | PASS |
| `C1_DD3_CAP3_AT1_AT2_CAUSAL` | `c1_zero_copy_exact_parity` | 35.911 | 45.815 | 46.662 | 47.476 | 45157 | 925274 | PASS | PASS |
| `C1_DD2_AQ0_AT1_AT2_OFFLINE` | `c1_zero_copy_narrow_policy` | 31.393 | 38.746 | 40.017 | 41.379 | 45157 | 925274 | PASS | PASS |
| `C1_DD4_AQ027_AT1_AT2_OFFLINE` | `c1_zero_copy_narrow_policy` | 31.594 | 39.885 | 41.591 | 42.057 | 45157 | 925274 | PASS | PASS |
| `C3_AT7_COMPOSITE_OFFLINE` | `c3_attention_controller_4gate` | 53.877 | 62.789 | 70.261 | 71.475 | 153963 | 3989746 | MISS | MISS |
| `C5_AM3_D128_F32_OFFLINE` | `c5_associative_pareto` | 37.372 | 44.775 | 46.554 | 48.357 | 55732 | 4352 | PASS | PASS |
| `C5_AM4_D512_F32_OFFLINE` | `c5_associative_pareto` | 48.327 | 57.569 | 60.049 | 61.052 | 55732 | 16640 | PASS | MISS |

## 2. Zero-Copy `DD1` + `DD3_CAP3_AT1_AT2` Sub-Stage Profile (`FastDoc + Reset < 2.0 ms` Target)

| Workload | Cands | Base E3 | FastDoc | IndexBuild | LazyAcq+Read | Elig+BC1 | Reset | `FastDoc+Reset` | `<2ms` | `AT2/AT1` Exits | Fanout `p50/p95/max` | Arena (B) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :---: | ---: | ---: | ---: |
| `W1_shortrun` | 1210 | 37.35 ms | 0.841 ms | 5.50 ms | 2.77 ms | 0.23 ms | 0.0030 ms | **0.845 ms** | PASS | `375/101` | `30/69/69` | 851978 |
| `W10_nested_overlap_stress` | 1423 | 47.86 ms | 0.004 ms | 18.85 ms | 37.94 ms | 0.58 ms | 0.0009 ms | **0.005 ms** | PASS | `0/0` | `63/63/63` | 1059728 |
| `NL_GUM_NEWS` | 150 | 3.47 ms | 0.000 ms | 0.68 ms | 0.04 ms | 0.02 ms | 0.0009 ms | **0.001 ms** | PASS | `81/28` | `4/12/16` | 1059728 |
| `NL_LITBANK_NESTED` | 149 | 8.44 ms | 0.091 ms | 0.84 ms | 0.05 ms | 0.02 ms | 0.0008 ms | **0.091 ms** | PASS | `88/12` | `8/26/40` | 1059728 |
| `WM_S1_DENSE_REPEATED_ENTITIES` | 1431 | 15.56 ms | 0.000 ms | 8.75 ms | 7.02 ms | 0.40 ms | 0.0007 ms | **0.001 ms** | PASS | `286/1` | `60/60/60` | 1078056 |
| `WC_S1_CAP_BOUNDARY_48_576` | 161 | 1.09 ms | 0.027 ms | 0.58 ms | 0.01 ms | 0.01 ms | 0.0005 ms | **0.027 ms** | PASS | `159/0` | `43/43/43` | 1078056 |
| `WC_S2_REPEATED_MENTION_FANOUT` | 1134 | 11.96 ms | 0.000 ms | 4.42 ms | 3.99 ms | 0.28 ms | 0.0005 ms | **0.001 ms** | PASS | `190/189` | `60/60/60` | 1078056 |
| `WC_S3_CONFLICTING_BINDINGS_COMPETING` | 553 | 8.26 ms | 0.000 ms | 1.47 ms | 0.25 ms | 0.06 ms | 0.0003 ms | **0.000 ms** | PASS | `415/0` | `60/60/60` | 1078056 |
| `WC_S4_SPARSE_INTERVENTION_HIGH_CONF` | 960 | 6.64 ms | 0.000 ms | 2.68 ms | 1.72 ms | 0.14 ms | 0.0004 ms | **0.000 ms** | PASS | `634/0` | `60/60/60` | 1078056 |
| `WC_S5_STRICT_CAUSAL_PREFIX_STREAM` | 24 | 1.57 ms | 0.064 ms | 0.31 ms | 0.01 ms | 0.01 ms | 0.0002 ms | **0.064 ms** | PASS | `12/0` | `24/26/26` | 1078056 |

## 3. All `24` Workloads (`RV_E3` vs Phase B `DR7` vs `C1_DD3` vs `C1_DD4` vs `C3_AT7` vs `AM3_D128`)

| Workload | `RV_E3` p50/p95 | `PB_DR7` p50/p95 | `C1_DD3_OFF` p50/p95 | `C1_DD3_CAU` p50/p95 | `C1_DD4` p50/p95 | `C3_AT7` p50/p95 | `AM3_D128` p50/p95 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `W0_mechanical_offsets` | 0.02/0.04 ms | 0.06/0.10 ms | 0.03/0.06 ms | 0.03/0.06 ms | 0.02/0.04 ms | 0.03/0.06 ms | 0.03/0.06 ms |
| `W1_shortrun` | 30.25/39.34 ms | 54.48/66.18 ms | 37.38/46.82 ms | 35.91/45.82 ms | 31.59/39.89 ms | 53.88/62.79 ms | 37.37/44.77 ms |
| `W2_diverse_1x` | 25.70/34.22 ms | 32.21/43.30 ms | 29.60/39.19 ms | 29.42/38.10 ms | 25.19/33.59 ms | 28.41/36.44 ms | 29.73/37.35 ms |
| `W7_ORIG_RUNON_25K` | 18.55/26.29 ms | 18.37/26.03 ms | 17.22/25.59 ms | 18.67/26.12 ms | 19.17/25.67 ms | 18.44/26.70 ms | 18.71/26.56 ms |
| `W7B_DV7_ENTITY_BEARING_32K` | 13.55/16.27 ms | 45.61/53.34 ms | 25.69/29.60 ms | 20.87/25.38 ms | 18.12/22.44 ms | 46.77/53.87 ms | 21.83/24.17 ms |
| `W7B_EK01_ENTITY_RUNON_25K` | 84.92/101.01 ms | 267.18/331.37 ms | 226.93/254.77 ms | 160.39/177.54 ms | 182.23/201.05 ms | 283.53/346.21 ms | 139.39/162.89 ms |
| `W9_entity_free_background` | 21.95/30.90 ms | 26.99/35.16 ms | 23.16/32.63 ms | 24.47/32.83 ms | 21.16/30.01 ms | 26.08/34.76 ms | 26.02/33.82 ms |
| `W10_nested_overlap_stress` | 43.40/54.15 ms | 99.22/135.06 ms | 93.27/112.44 ms | 73.84/92.26 ms | 67.27/98.54 ms | 89.34/120.96 ms | 62.40/80.84 ms |
| `NL_HIGH_DENSITY` | 13.34/16.48 ms | 25.62/33.09 ms | 16.07/21.37 ms | 16.63/21.15 ms | 13.70/18.43 ms | 22.19/27.29 ms | 17.89/21.70 ms |
| `NL_CROSSNER_TECH` | 7.34/10.45 ms | 14.30/17.14 ms | 9.49/12.60 ms | 9.04/12.98 ms | 7.95/10.37 ms | 11.28/14.33 ms | 9.98/12.49 ms |
| `NL_WNUT_UGC_LOWER` | 8.86/12.79 ms | 15.69/29.12 ms | 11.51/15.56 ms | 11.27/15.63 ms | 9.21/12.57 ms | 13.79/23.26 ms | 12.59/16.16 ms |
| `NL_GUM_NEWS` | 3.01/4.11 ms | 5.00/7.38 ms | 3.64/5.09 ms | 3.57/4.98 ms | 3.15/4.18 ms | 4.09/6.12 ms | 3.85/4.92 ms |
| `NL_LITBANK_NESTED` | 7.01/9.65 ms | 10.32/12.99 ms | 7.61/10.66 ms | 7.92/10.64 ms | 7.17/9.68 ms | 8.95/11.57 ms | 8.13/10.66 ms |
| `NL_ENTITY_FREE` | 7.24/9.53 ms | 9.07/12.32 ms | 8.01/10.83 ms | 7.90/10.56 ms | 7.41/9.79 ms | 8.53/10.63 ms | 8.28/10.41 ms |
| `WM_S1_DENSE_REPEATED_ENTITIES` | 13.00/18.89 ms | 48.34/66.83 ms | 26.20/38.98 ms | 23.80/32.54 ms | 19.95/27.33 ms | 44.51/68.58 ms | 23.12/31.72 ms |
| `WM_S2_COMPETING_SAME_SURFACE` | 7.95/11.16 ms | 20.09/27.02 ms | 11.29/16.05 ms | 10.34/14.25 ms | 9.19/12.07 ms | 20.23/27.35 ms | 11.49/15.16 ms |
| `WM_S3_LONG_RECURRENCE_GAPS` | 6.35/9.32 ms | 12.79/18.88 ms | 6.47/9.58 ms | 6.55/9.70 ms | 6.33/9.44 ms | 12.71/17.82 ms | 7.00/10.08 ms |
| `WM_S4_LONG_NATURAL_DISCOURSE` | 4.29/6.17 ms | 5.90/7.77 ms | 4.69/6.35 ms | 4.89/6.46 ms | 4.34/5.73 ms | 5.34/6.65 ms | 5.32/6.42 ms |
| `WM_S5_CAPACITY_EXHAUSTION` | 4.87/6.29 ms | 12.80/17.56 ms | 6.82/9.65 ms | 6.90/9.22 ms | 5.06/6.77 ms | 9.53/13.07 ms | 6.67/9.36 ms |
| `WC_S1_CAP_BOUNDARY_48_576` | 0.80/1.22 ms | 3.42/4.47 ms | 1.26/1.88 ms | 1.37/1.92 ms | 0.87/1.38 ms | 2.20/3.11 ms | 1.41/1.76 ms |
| `WC_S2_REPEATED_MENTION_FANOUT` | 10.07/13.50 ms | 28.16/38.47 ms | 17.36/22.89 ms | 16.06/21.47 ms | 13.48/17.65 ms | 28.49/38.45 ms | 15.96/21.81 ms |
| `WC_S3_CONFLICTING_BINDINGS_COMPETING` | 6.47/9.14 ms | 16.11/21.61 ms | 8.09/11.21 ms | 8.23/11.59 ms | 7.22/9.92 ms | 15.29/20.86 ms | 9.43/12.51 ms |
| `WC_S4_SPARSE_INTERVENTION_HIGH_CONF` | 5.78/8.17 ms | 24.11/31.60 ms | 10.04/13.55 ms | 9.09/12.09 ms | 6.80/9.23 ms | 21.14/28.98 ms | 9.93/12.67 ms |
| `WC_S5_STRICT_CAUSAL_PREFIX_STREAM` | 1.42/2.08 ms | 2.90/3.73 ms | 1.88/2.52 ms | 1.79/2.64 ms | 1.52/2.15 ms | 1.95/2.69 ms | 1.74/2.45 ms |
