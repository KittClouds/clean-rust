# FEATURE-REUSE-AND-SCHEDULING-ATLAS · Shared FR3 Cache, Deferred Typing & Diagnostic Overhead

| Workload | Survivor Rate (`q >= tau_exist`) | `RV_E3` Operational p50 (ms) | `RV_DIAG_DEF_ON` p50 (ms) | `RV_DIAG_OA10` p50 (ms) | Diag / Op Ratio | `DIAG_DEF_ON` Deferred | `DIAG_OA10` Deferred |
|---|---:|---:|---:|---:|---:|---:|---:|
| `W0_mechanical_offsets` | 11.54% | 0.018 | 0.033 | 0.033 | 1.89x | 0 | 0 |
| `W1_shortrun` | 8.89% | 33.829 | 53.929 | 48.848 | 1.59x | 44 | 0 |
| `W2_diverse_1x` | 0.31% | 28.964 | 53.622 | 49.292 | 1.85x | 39 | 0 |
| `W7_ORIG_RUNON_25K` | 0.00% | 23.229 | 22.170 | 22.825 | 0.95x | 0 | 0 |
| `W7B_DV7_ENTITY_BEARING_32K` | 15.22% | 14.115 | 37.840 | 37.881 | 2.68x | 2 | 0 |
| `W7B_EK01_ENTITY_RUNON_25K` | 16.00% | 84.199 | 214.740 | 216.267 | 2.55x | 1056 | 0 |
| `W9_entity_free_background` | 0.00% | 27.363 | 48.489 | 49.925 | 1.77x | 0 | 0 |
| `W10_nested_overlap_stress` | 2.78% | 50.443 | 148.161 | 143.919 | 2.94x | 0 | 0 |
| `NL_HIGH_DENSITY` | 11.34% | 15.027 | 39.978 | 38.705 | 2.66x | 26 | 0 |
| `NL_CROSSNER_TECH` | 10.45% | 9.184 | 24.885 | 23.433 | 2.71x | 13 | 0 |
| `NL_WNUT_UGC_LOWER` | 7.13% | 11.535 | 23.848 | 22.630 | 2.07x | 20 | 0 |
| `NL_GUM_NEWS` | 10.34% | 4.014 | 8.973 | 8.905 | 2.24x | 7 | 0 |
| `NL_LITBANK_NESTED` | 5.91% | 8.984 | 18.357 | 18.735 | 2.04x | 2 | 0 |
| `NL_ENTITY_FREE` | 3.60% | 8.912 | 17.062 | 16.535 | 1.91x | 7 | 0 |
