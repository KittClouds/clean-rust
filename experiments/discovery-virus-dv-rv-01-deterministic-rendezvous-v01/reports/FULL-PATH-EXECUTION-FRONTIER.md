# FULL-PATH-EXECUTION-FRONTIER · 14-Workload Operational & Diagnostic Latency Frontier

- **Campaign:** `discovery-virus-dv-rv-01-deterministic-rendezvous-v01`
- **Protocol:** `3` fresh single-threaded child processes (`seeds 101, 202, 303`) × interleaved randomized arm order × `5` warmups + `30` measured reps (`90` obs/cell; bounded `2500ms` cap on unoptimized baseline stress)
- **Isolation Status:** `QUIET_HOST_ISOLATED` (median host CPU busy: `14.45%`)
- **Exact Decision & Fingerprint Parity (`RV_E0`..`RV_E4` & `RV_DIAG_DEF_ON`):** `true`

| Workload | Bytes | Cands | Outs | `RV_E0` p50 (ms) | `RV_E1` p50 (ms) | `RV_E2` p50 (ms) | `RV_E3` p50 (ms) | `RV_E4` p50 (ms) | `RV_DIAG_ON` p50 (ms) | `E3` vs `E0` | `E3` vs `E1` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `W0_mechanical_offsets` | 94 | 26 | 2 | 0.060 | 0.036 | 0.018 | 0.018 | 0.018 | 0.033 | 3.43x | 2.03x |
| `W1_shortrun` | 159398 | 13872 | 1210 | 70.916 | 57.596 | 32.303 | 33.829 | 31.066 | 53.929 | 2.10x | 1.70x |
| `W2_diverse_1x` | 159398 | 14517 | 45 | 79.275 | 50.577 | 28.352 | 28.964 | 30.288 | 53.622 | 2.74x | 1.75x |
| `W7_ORIG_RUNON_25K` | 159398 | 0 | 0 | 27.052 | 26.862 | 23.006 | 23.229 | 23.106 | 22.170 | 1.16x | 1.16x |
| `W7B_DV7_ENTITY_BEARING_32K` | 32773 | 10999 | 1435 | 68.504 | 34.036 | 14.039 | 14.115 | 13.763 | 37.840 | 4.85x | 2.41x |
| `W7B_EK01_ENTITY_RUNON_25K` | 159398 | 52782 | 7388 | 345.741 | 191.781 | 86.635 | 84.199 | 91.129 | 214.740 | 4.11x | 2.28x |
| `W9_entity_free_background` | 159398 | 14203 | 0 | 81.601 | 47.721 | 26.173 | 27.363 | 26.888 | 48.489 | 2.98x | 1.74x |
| `W10_nested_overlap_stress` | 159398 | 51231 | 1423 | 276.042 | 125.836 | 51.630 | 50.443 | 48.023 | 148.161 | 5.47x | 2.49x |
| `NL_HIGH_DENSITY` | 32586 | 6792 | 711 | 67.336 | 36.847 | 14.809 | 15.027 | 15.065 | 39.978 | 4.48x | 2.45x |
| `NL_CROSSNER_TECH` | 21823 | 4266 | 409 | 39.346 | 22.012 | 9.005 | 9.184 | 8.879 | 24.885 | 4.28x | 2.40x |
| `NL_WNUT_UGC_LOWER` | 32730 | 5807 | 406 | 39.308 | 24.622 | 11.331 | 11.535 | 10.943 | 23.848 | 3.41x | 2.13x |
| `NL_GUM_NEWS` | 10921 | 1508 | 150 | 13.958 | 8.167 | 4.123 | 4.014 | 4.119 | 8.973 | 3.48x | 2.03x |
| `NL_LITBANK_NESTED` | 28887 | 2587 | 149 | 27.640 | 16.817 | 9.607 | 8.984 | 7.631 | 18.357 | 3.08x | 1.87x |
| `NL_ENTITY_FREE` | 32746 | 3085 | 110 | 26.192 | 16.583 | 9.525 | 8.912 | 8.999 | 17.062 | 2.94x | 1.86x |
