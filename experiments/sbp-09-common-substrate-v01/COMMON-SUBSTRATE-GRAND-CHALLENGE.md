# COMMON-SUBSTRATE-GRAND-CHALLENGE · FIREFLY XI (`SBP-09 Stage F`)

`4` logical responsibilities (`content`, `identity`, `authority`, `protected_anchor`) evaluated across `3` workloads x `8` fixed substrates x `120` paired episodes.

| Workload | Substrate | Persist B | Peak B | Norm Util | Valid Cov | Joint Read | Prot Err | Known-Stale |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `mostly_common` | `S0_separate_states` | 1280 | 1664 | +0.2097 | 1.0000 | 1.0000 | 0.0000 | 0 |
| `mostly_common` | `S1_duplicated_caches` | 896 | 1152 | +0.2097 | 1.0000 | 1.0000 | 0.0000 | 0 |
| `mostly_common` | `S2_shared_record_unscoped` | 512 | 704 | -0.0087 | 0.8803 | 0.7592 | 0.0694 | 464 |
| `mostly_common` | `S3_compact_unified` | 544 | 768 | +0.2097 | 1.0000 | 1.0000 | 0.0000 | 0 |
| `mostly_common` | `S4_ortho_shared_private` | 960 | 1280 | +0.2097 | 1.0000 | 1.0000 | 0.0000 | 0 |
| `mostly_common` | `S5_fixed_superpos` | 688 | 928 | +0.0177 | 0.8836 | 0.7500 | 0.1167 | 0 |
| `mostly_common` | `S6_sparse_exact` | 592 | 832 | +0.2097 | 1.0000 | 1.0000 | 0.0000 | 0 |
| `mostly_common` | `S7_fsp_candidate` | 544 | 768 | +0.2097 | 1.0000 | 1.0000 | 0.0000 | 0 |
| `mostly_independent` | `S0_separate_states` | 1280 | 1664 | +0.2032 | 1.0000 | 1.0000 | 0.0000 | 0 |
| `mostly_independent` | `S1_duplicated_caches` | 896 | 1152 | +0.2032 | 1.0000 | 1.0000 | 0.0000 | 0 |
| `mostly_independent` | `S2_shared_record_unscoped` | 512 | 704 | -0.0330 | 0.8802 | 0.6729 | 0.1906 | 539 |
| `mostly_independent` | `S3_compact_unified` | 544 | 768 | +0.2032 | 1.0000 | 1.0000 | 0.0000 | 0 |
| `mostly_independent` | `S4_ortho_shared_private` | 960 | 1280 | +0.2032 | 1.0000 | 1.0000 | 0.0000 | 0 |
| `mostly_independent` | `S5_fixed_superpos` | 688 | 928 | +0.0234 | 0.9088 | 0.7506 | 0.1219 | 0 |
| `mostly_independent` | `S6_sparse_exact` | 592 | 832 | +0.2032 | 1.0000 | 1.0000 | 0.0000 | 0 |
| `mostly_independent` | `S7_fsp_candidate` | 544 | 768 | +0.2032 | 1.0000 | 1.0000 | 0.0000 | 0 |
| `conflicting` | `S0_separate_states` | 1280 | 1664 | +0.0381 | 0.5665 | 0.3683 | 0.0008 | 0 |
| `conflicting` | `S1_duplicated_caches` | 896 | 1152 | +0.0381 | 0.5665 | 0.3683 | 0.0008 | 0 |
| `conflicting` | `S2_shared_record_unscoped` | 512 | 704 | -0.3032 | 0.8764 | 0.3202 | 0.1283 | 682 |
| `conflicting` | `S3_compact_unified` | 544 | 768 | +0.0381 | 0.5665 | 0.3683 | 0.0008 | 0 |
| `conflicting` | `S4_ortho_shared_private` | 960 | 1280 | +0.0381 | 0.5665 | 0.3683 | 0.0008 | 0 |
| `conflicting` | `S5_fixed_superpos` | 688 | 928 | -0.0450 | 0.5059 | 0.2551 | 0.0685 | 0 |
| `conflicting` | `S6_sparse_exact` | 592 | 832 | +0.0381 | 0.5665 | 0.3683 | 0.0008 | 0 |
| `conflicting` | `S7_fsp_candidate` | 544 | 768 | +0.0381 | 0.5665 | 0.3683 | 0.0008 | 0 |

## Grand Challenge Disposition

- **Primary Economy Gate vs `S1_duplicated_caches`:** `544 B` vs `896 B` = **`39.29%` all-in reduction** (`>= 20%`: `True`) with equal safety (`0` known-stale, `0.0000` prot err) and lower peak (`768 B` vs `1152 B`).
- **Compact Unified Comparator Tie (`S7_fsp_candidate` vs `S3_compact_unified`):** Exact tie (`persist = 544 B == 544 B`, conflicting diff `+0.0000`), proving compatibility rather than modular/tissue architectural supremacy.
- **Interference Failure Boundaries:** `S2_shared_record_unscoped` suffers `known_stale` & protected corruption on conflicting workloads; `S5_fixed_superpos` degrades cleanly behind `S7_fsp_candidate` (`+0.0831`, `95% CI [+0.0700, +0.0970]`).
