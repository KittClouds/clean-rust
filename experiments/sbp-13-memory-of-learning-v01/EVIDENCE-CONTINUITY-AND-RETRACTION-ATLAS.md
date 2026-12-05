# EVIDENCE CONTINUITY AND RETRACTION ATLAS (`Stage D2 · d=8, K=32`)

- **Gate D Exact Response Tolerance (`<= 1e-8 fp64`, `<= 1e-5 fp32`):** `PASS=True`

| Arm | Max fp64 Disc | Max fp32 Disc | Disjoint Cov | Overlap8 Cov | Retract1 Cov | Retract4 Cov | Reissue Gen2 Cov |
|---|---:|---:|---:|---:|---:|---:|---:|
| full_records | 1.01e-14 | 1.67e-06 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 |
| gbc_only | 5.55e-15 | 0.00e+00 | 1.00 | 0.00 | 0.00 | 0.00 | 0.00 |
| contrib_receipt_stats | 1.01e-14 | 1.67e-06 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 |
| bounded_fifo_records | 0.00e+00 | 0.00e+00 | 0.00 | 1.00 | 1.00 | 1.00 | 0.00 |
| versioned_tombstone_stats | 1.01e-14 | 1.67e-06 | 1.00 | 1.00 | 1.00 | 1.00 | 1.00 |
