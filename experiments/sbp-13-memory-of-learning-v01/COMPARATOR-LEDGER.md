# COMPARATOR LEDGER (`FIREFLY XV · SBP-13`)

Full comparator results on primary Stage E2 (`d=16, K=32, 4 KiB / 8 KiB`) and Stage B1 (`recurrence_active`).

## Stage E2 Comparators (120 Paired EVAL Episodes)

| Arm | Config | Joint Success | Old Mean MSE | New E MSE | Old Max Deg | Persist B | Peak B | Missed Alloc |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| continuity_capsule | `{"alpha": 0.01}` | 1.0000 | 0.00000 | 0.00000 | 0.00000 | 3700 | 5748 | 0 |
| ctx_map_nlms_bank | `{"eta": 1.0}` | 0.0250 | 0.14957 | 0.14537 | 0.00000 | 640 | 640 | 0 |
| ctx_packed_ridge_fp32 | `{"alpha": 0.01}` | 1.0000 | 0.00000 | 0.00000 | 0.00000 | 3700 | 5748 | 0 |
| ctx_packed_ridge_fp64 | `{"alpha": 0.01}` | 0.0000 | 0.50000 | 1.00000 | 0.00000 | 2928 | 7024 | 360 |
| frozen | `{}` | 0.0000 | 1.00000 | 1.00000 | 0.00000 | 160 | 160 | 0 |
| joint_full_history_diag | `{"alpha": 0.01}` | 1.0000 | 0.00000 | 0.00000 | 0.00000 | 3700 | 5748 | 0 |
| replay_bank | `{"eta": 1.0, "replay_cap": 8}` | 0.7000 | 0.03912 | 0.03773 | 0.00000 | 3680 | 3680 | 0 |
| shared_nlms | `{"eta": 0.1}` | 0.0000 | 0.91065 | 0.73519 | 0.40319 | 256 | 256 | 0 |
| stats_plus_receipts | `{"alpha": 0.01}` | 0.0000 | 0.75000 | 1.00000 | 0.00000 | 4008 | 5348 | 480 |
