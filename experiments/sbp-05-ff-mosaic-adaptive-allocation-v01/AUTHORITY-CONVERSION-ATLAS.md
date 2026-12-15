# Authority Conversion Atlas (`SBP-05 Stage B / M5c`)

Exhaustive exact-state verification over all `2^8 = 256` true obsolete subsets `S` across 11 authority conversion operators.

| Operator | States Passed (`D_old <= D_new`) | Sound (`S <= D_new`) | Invariant Holds | Mean Excess Blocked |
|---|---|---|---|---|
| `op1_groupOR_to_exact_conservative` | `256/256` | `256/256` | `True` | `3.5000` |
| `op1b_groupOR_to_exact_UNSOUND_optimistic` | `1/256` | `4/256` | `False` | `0.8750` |
| `op2_split_coarser_to_finer_conservative` | `256/256` | `256/256` | `True` | `3.5000` |
| `op3_merge_finer_to_coarser` | `256/256` | `256/256` | `True` | `3.5000` |
| `op4_repartition_intersecting_OR` | `256/256` | `256/256` | `True` | `3.1250` |
| `op5_exact_to_groupOR` | `256/256` | `256/256` | `True` | `3.5000` |
| `op6_sparse_overflow_to_groupOR_conservative` | `256/256` | `256/256` | `True` | `3.3125` |
| `op6b_sparse_overflow_UNSOUND_truncate` | `37/256` | `37/256` | `False` | `0.0000` |
| `op7_bloom_saturated_to_exact_conservative` | `256/256` | `256/256` | `True` | `2.0000` |
| `op8_budget_shrink_exact_to_g4` | `256/256` | `256/256` | `True` | `3.5000` |
| `op9_budget_expand_g4_to_exact_conservative` | `256/256` | `256/256` | `True` | `3.5000` |
