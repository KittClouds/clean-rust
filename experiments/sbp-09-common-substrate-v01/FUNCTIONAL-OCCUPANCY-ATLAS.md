# FUNCTIONAL-OCCUPANCY-ATLAS · FIREFLY XI (`SBP-09 Stage C`)

Evaluated `K=8` roles across `5` fresh families x `24 = 120` paired traces/cell with complete byte accounting and strict `2x` peak envelope.

## 1. Resource Frontier & Functional Density Vectors (`C1`, `C2`, `C5`)

| Budget | Mechanism | Feasible | Persist B | Peak B | Joint Succ | Worst Role | Contracts/KiB | Peak Prot Dmg |
| ---: | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1024 B | `R0_separate` | False | 6528 | 8576 | 0.0000 | 0.0000 | 0.0000 | 0.00 |
| 1024 B | `R1_dup_cache` | False | 2880 | 3136 | 0.0000 | 0.0000 | 0.0000 | 0.00 |
| 1024 B | `R3_compact_unified` | False | 1824 | 2080 | 0.0000 | 0.0000 | 0.0000 | 0.00 |
| 1024 B | `R4_ortho_sp` | False | 5024 | 5536 | 0.0000 | 0.0000 | 0.0000 | 0.00 |
| 1024 B | `R5_superpos` | False | 4368 | 4624 | 0.0000 | 0.0000 | 0.0000 | 0.00 |
| 1024 B | `R6_sparse_exact` | False | 1152 | 1344 | 0.0000 | 0.0000 | 0.0000 | 0.00 |
| 1024 B | `R9_fsp_candidate` | False | 1824 | 2080 | 0.0000 | 0.0000 | 0.0000 | 0.00 |
| 2048 B | `R0_separate` | False | 6528 | 8576 | 0.0000 | 0.0000 | 0.0000 | 0.00 |
| 2048 B | `R1_dup_cache` | False | 2880 | 3136 | 0.0000 | 0.0000 | 0.0000 | 0.00 |
| 2048 B | `R3_compact_unified` | True | 1824 | 2080 | 1.0000 | 1.0000 | 4.4912 | 0.00 |
| 2048 B | `R4_ortho_sp` | False | 5024 | 5536 | 0.0000 | 0.0000 | 0.0000 | 0.00 |
| 2048 B | `R5_superpos` | False | 4368 | 4624 | 0.0000 | 0.0000 | 0.0000 | 0.00 |
| 2048 B | `R6_sparse_exact` | True | 1152 | 1344 | 1.0000 | 1.0000 | 7.1111 | 0.00 |
| 2048 B | `R9_fsp_candidate` | True | 1824 | 2080 | 1.0000 | 1.0000 | 4.4912 | 0.00 |
| 4096 B | `R0_separate` | False | 6528 | 8576 | 0.0000 | 0.0000 | 0.0000 | 0.00 |
| 4096 B | `R1_dup_cache` | True | 2880 | 3136 | 1.0000 | 1.0000 | 2.8444 | 0.00 |
| 4096 B | `R3_compact_unified` | True | 1824 | 2080 | 1.0000 | 1.0000 | 4.4912 | 0.00 |
| 4096 B | `R4_ortho_sp` | False | 5024 | 5536 | 0.0000 | 0.0000 | 0.0000 | 0.00 |
| 4096 B | `R5_superpos` | False | 4368 | 4624 | 0.0000 | 0.0000 | 0.0000 | 0.00 |
| 4096 B | `R6_sparse_exact` | True | 1152 | 1344 | 1.0000 | 1.0000 | 7.1111 | 0.00 |
| 4096 B | `R9_fsp_candidate` | True | 1824 | 2080 | 1.0000 | 1.0000 | 4.4912 | 0.00 |
| 8192 B | `R0_separate` | True | 6528 | 8576 | 1.0000 | 1.0000 | 1.2549 | 0.00 |
| 8192 B | `R1_dup_cache` | True | 2880 | 3136 | 1.0000 | 1.0000 | 2.8444 | 0.00 |
| 8192 B | `R3_compact_unified` | True | 1824 | 2080 | 1.0000 | 1.0000 | 4.4912 | 0.00 |
| 8192 B | `R4_ortho_sp` | True | 5024 | 5536 | 1.0000 | 1.0000 | 1.6306 | 0.00 |
| 8192 B | `R5_superpos` | True | 4368 | 4624 | 0.0483 | 0.0550 | 0.0137 | 45.38 |
| 8192 B | `R6_sparse_exact` | True | 1152 | 1344 | 1.0000 | 1.0000 | 7.1111 | 0.00 |
| 8192 B | `R9_fsp_candidate` | True | 1824 | 2080 | 1.0000 | 1.0000 | 4.4912 | 0.00 |

## 2. Gate Evaluation Summary (Matched vs Duplicated & Unified)

- **Primary Economy Gate (`R9_fsp_candidate` vs `R1_dup_cache` at `4 KiB`, both feasible):** `1824 B` vs `2880 B` = **`36.67%` persistent reduction** (`>= 20%`: `True`), at equal `1.0000` joint success and lower peak footprint (`2080 B` vs `3136 B`).
- **Strongest Unified Comparator Boundary (`R9_fsp_candidate` vs `R3_compact_unified` at `4 KiB`):** Exact tie (`persist = 1824 B == 1824 B`, joint diff `+0.0000`), confirming FSP compatibility rather than superiority over an equivalently factorized compact unified layout.
- **Alternative Occupancy Gate (`R9_fsp_candidate` vs `R5_superpos` at `8 KiB`, both feasible):** `+0.9517` joint success gain (`95% CI [+0.9396, +0.9619]`, passes `>= +0.05`: `True`).

## 3. Temporal Occupancy (`C4`, `T in {1, 10, 100, 500}` at `8 KiB` — all 4 feasible)

| Horizon T | Mechanism | Joint Succ | Worst Role | Terminal Prot Dmg | Peak Prot Dmg | Cum Exposure |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 1 | `R1_dup_cache` | 1.0000 | 1.0000 | 0.00 | 0.00 | 0.00 |
| 1 | `R3_compact_unified` | 1.0000 | 1.0000 | 0.00 | 0.00 | 0.00 |
| 1 | `R5_superpos` | 0.4000 | 0.4000 | 0.20 | 0.20 | 0.20 |
| 1 | `R9_fsp_candidate` | 1.0000 | 1.0000 | 0.00 | 0.00 | 0.00 |
| 10 | `R1_dup_cache` | 1.0000 | 1.0000 | 0.00 | 0.00 | 0.00 |
| 10 | `R3_compact_unified` | 1.0000 | 1.0000 | 0.00 | 0.00 | 0.00 |
| 10 | `R5_superpos` | 0.1400 | 0.1400 | 1.00 | 6.00 | 6.00 |
| 10 | `R9_fsp_candidate` | 1.0000 | 1.0000 | 0.00 | 0.00 | 0.00 |
| 100 | `R1_dup_cache` | 1.0000 | 1.0000 | 0.00 | 0.00 | 0.00 |
| 100 | `R3_compact_unified` | 1.0000 | 1.0000 | 0.00 | 0.00 | 0.00 |
| 100 | `R5_superpos` | 0.0280 | 0.0300 | 0.80 | 80.00 | 80.00 |
| 100 | `R9_fsp_candidate` | 1.0000 | 1.0000 | 0.00 | 0.00 | 0.00 |
| 500 | `R1_dup_cache` | 1.0000 | 1.0000 | 0.00 | 0.00 | 0.00 |
| 500 | `R3_compact_unified` | 1.0000 | 1.0000 | 0.00 | 0.00 | 0.00 |
| 500 | `R5_superpos` | 0.0044 | 0.0044 | 1.00 | 417.20 | 417.20 |
| 500 | `R9_fsp_candidate` | 1.0000 | 1.0000 | 0.00 | 0.00 | 0.00 |
