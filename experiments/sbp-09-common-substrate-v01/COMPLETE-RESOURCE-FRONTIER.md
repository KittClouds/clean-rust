# COMPLETE-RESOURCE-FRONTIER · FIREFLY XI (`SBP-09`)

All-in persistent and peak byte accounting across Stages `C` (`K=8` roles, `4 KiB` / `8 KiB`) and `F` (`K=4` roles).

## 1. Stage C Frontier (`K=8`, `4 KiB` vs `8 KiB` Feasibility)

| Mechanism | Persist B | Peak B | Fits 2 KiB | Fits 4 KiB | Fits 8 KiB | Contracts/KiB (at min feasible) | Joint Succ |
| --- | ---: | ---: | --- | --- | --- | ---: | ---: |
| `R0_separate` | 6528 | 8576 | False | False | True | 1.2549 | 1.0000 |
| `R1_dup_cache` | 2880 | 3136 | False | True | True | 2.8444 | 1.0000 |
| `R3_compact_unified` | 1824 | 2080 | True | True | True | 4.4912 | 1.0000 |
| `R4_ortho_sp` | 5024 | 5536 | False | False | True | 1.6306 | 1.0000 |
| `R5_superpos` | 4368 | 4624 | False | False | True | 0.0137 | 0.0483 |
| `R6_sparse_exact` | 1152 | 1344 | True | True | True | 7.1111 | 1.0000 |
| `R9_fsp_candidate` | 1824 | 2080 | True | True | True | 4.4912 | 1.0000 |

## 2. Stage F All-In Frontier (`K=4`, `mostly_common` & `conflicting`)

| Substrate | Persist B | Peak B | Mostly Common Util | Conflicting Util | Known-Stale | Prot Err (Conflicting) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `S0_separate_states` | 1280 | 1664 | +0.2097 | +0.0381 | 0 | 0.0008 |
| `S1_duplicated_caches` | 896 | 1152 | +0.2097 | +0.0381 | 0 | 0.0008 |
| `S2_shared_record_unscoped` | 512 | 704 | -0.0087 | -0.3032 | 682 | 0.1283 |
| `S3_compact_unified` | 544 | 768 | +0.2097 | +0.0381 | 0 | 0.0008 |
| `S4_ortho_shared_private` | 960 | 1280 | +0.2097 | +0.0381 | 0 | 0.0008 |
| `S5_fixed_superpos` | 688 | 928 | +0.0177 | -0.0450 | 0 | 0.0685 |
| `S6_sparse_exact` | 592 | 832 | +0.2097 | +0.0381 | 0 | 0.0008 |
| `S7_fsp_candidate` | 544 | 768 | +0.2097 | +0.0381 | 0 | 0.0008 |
