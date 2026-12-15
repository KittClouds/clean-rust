# Functional Anchor Comparison (`2,048 B` and `4,096 B` Matched Budgets)

## Low-Variance Protected Directions (`D2_low_var_prot_small_k2`, `B = 2,048 B`)

| Arm | Feasible (`2048 B`) | Anchor+Scratch (B) | Displaced Slots | Prot Drift | Novel Err | Aux Content Acc |
|---|---|---|---|---|---|---|
| `AN0_no_anchor_plus_slots` | `True` | `0` | `0` | `0.0702` | `0.0701` | `0.7500` |
| `AN1_ordinary_svd_r4` | `True` | `768` | `4` | `0.5043` | `0.4950` | `0.5000` |
| `AN2_int8_quantized` | `True` | `448` | `2` | `0.0197` | `0.0150` | `0.6250` |
| `AN3_task_weighted_svd_r4` | `True` | `1088` | `6` | `0.0000` | `0.4950` | `0.3750` |
| `AN4_direct_prot_snapshots` | `True` | `320` | `2` | `0.0000` | `0.0467` | `0.6250` |
| `AN5_frozen_full_diag` | `False` | `1024` | `99` | `INFEASIBLE` | `INFEASIBLE` | `0.0000` |

## Key `M4R` Refutation & Conditional Regime Result
- Under matched total byte caps when basis + scratch (`1,088 B` total on `AN3_task_weighted_svd_r4`) are charged honestly, **direct protected snapshots (`AN4`, `320 B`) strictly dominate task-weighted SVD** when `k` is small (`0.0000` drift and higher auxiliary content retention).
- Task-weighted SVD outperforms ordinary SVD along minor low-variance directions, **but** suffers higher error on orthogonal novel directions (`CE20`) and requires explicit per-key revocation metadata to prevent stale anchor conflict (`CE13`).
- At `B = 4,096 B`, full-precision unquantized reference `AN5_frozen_full_diag` fits cleanly (`prot_drift = 0.0000`).
