# CONTINUITY VAULT GRAND CHALLENGE (`Stage E2 · d=16, K=32, 4 KiB / 8 KiB`)

- **Gate E (Joint Continuity >= 0.90 overall, >= 0.80/family):** `PASS=True` (`continuity_capsule=1.0000`, min family `1.0000`)
- **Strongest DEV-Selected Feasible Ordinary Comparator:** `ctx_packed_ridge_fp32` (`joint_success=1.0000`)
- **Gate F (Engineering Advantage >= +0.05 & CI low > 0):** `PASS=False` (`diff=+0.0000`, df=4 CI `[+0.0000, +0.0000]`, vs strongest DEV comparator `ctx_packed_ridge_fp32`)
- **Gate C3 (Future Acquisition E):** `PASS=True` (`new_E_mse=0.00000`, vs frozen `+1.00000`)
- **Gate G (Deterministic Integrity):** `PASS=True`

| Arm | E2 Joint | Old Mean MSE | New E MSE | Old Max Deg | Min Fam Cov | Persist B | Peak B | Missed Alloc |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| continuity_capsule | 1.0000 | 0.00000 | 0.00000 | 0.00000 | 1.0000 | 3700 | 5748 | 0 |
| ctx_packed_ridge_fp32 | 1.0000 | 0.00000 | 0.00000 | 0.00000 | 1.0000 | 3700 | 5748 | 0 |
| ctx_packed_ridge_fp64 | 0.0000 | 0.50000 | 1.00000 | 0.00000 | 0.4000 | 2928 | 7024 | 360 |
| ctx_map_nlms_bank | 0.0250 | 0.14957 | 0.14537 | 0.00000 | 1.0000 | 640 | 640 | 0 |
| replay_bank | 0.7000 | 0.03912 | 0.03773 | 0.00000 | 1.0000 | 3680 | 3680 | 0 |
| stats_plus_receipts | 0.0000 | 0.75000 | 1.00000 | 0.00000 | 0.2000 | 4008 | 5348 | 480 |
| shared_nlms | 0.0000 | 0.91065 | 0.73519 | 0.40319 | 1.0000 | 256 | 256 | 0 |
| frozen | 0.0000 | 1.00000 | 1.00000 | 0.00000 | 1.0000 | 160 | 160 | 0 |
| joint_full_history_diag | 1.0000 | 0.00000 | 0.00000 | 0.00000 | 1.0000 | 3700 | 5748 | 0 |
