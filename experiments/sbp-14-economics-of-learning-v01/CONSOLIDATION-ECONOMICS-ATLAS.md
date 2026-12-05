# CONSOLIDATION ECONOMICS ATLAS (`Stage D1 · d=16`)

- **Selected `lambda=0.99`**, **Gate D Retraction Discrepancy:** `max_fp64=4.88e-15`, `max_fp32=3.58e-06`, `PASS=True`.

| Arm | Persist B | Corrupt p=0.25 MSE | Auth Replace MSE | Unannounced Drift MSE |
|---|---:|---:|---:|---:|
| gbc_full | 1416 | 0.26698 | 0.00000 | 0.14020 |
| packed_fp32 | 708 | 0.26698 | 0.00000 | 0.14020 |
| diag_prior | 416 | 0.25079 | 0.00000 | 0.13157 |
| map_only_prior | 160 | 0.44336 | 0.00000 | 0.00000 |
| cold_raw_recompute | 4608 | 0.26698 | 0.00000 | 0.14020 |
| replay_32 | 2432 | 0.33488 | 0.00000 | 0.06208 |
| selective_receipts | 5960 | 0.26698 | 0.00000 | 0.14020 |
