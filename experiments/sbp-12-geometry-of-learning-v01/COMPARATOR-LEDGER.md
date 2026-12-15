# COMPARATOR LEDGER (`Stage B, C, D, E`)

## Stage B Primary (`B08_d64_rot_k100_K128 @ 8 KiB / 16 KiB`)
| Arm | Feasible | Iso MSE | Persist B | Peak B | Diagnostic Oracle? |
|---|:---:|---:|---:|---:|:---:|
| adagrad | True | 0.642168 | 1088 | 2112 | False |
| block_ridge_fp64 | True | 4.176749 | 5184 | 6208 | False |
| bounded_replay_cg_fp32 | True | 0.101405 | 4544 | 5632 | False |
| bounded_replay_cg_fp64 | True | 0.17612 | 4800 | 6912 | False |
| dc_fd_fp32 | True | 0.347806 | 4928 | 14464 | False |
| dc_fd_fp64 | True | 3.596013 | 5696 | 14976 | False |
| dc_fd_metric_proj | True | 0.114905 | 6256 | 13044 | False |
| diag_ridge | True | 10.722655 | 1600 | 2112 | False |
| frozen_zero | True | 0.997436 | 32 | 32 | False |
| full_rls_ref_fp64 | True | 0.0 | 17216 | 18240 | False |
| nlms | True | 0.494216 | 576 | 1088 | False |
| oracle_known_Q_diag | True | 3.010633 | 0 | 0 | True |
| packed_exact_rls_fp32 | False | BLOCKED | - | None | False |
| packed_exact_rls_fp64 | False | BLOCKED | - | None | False |
| plain_fd_fp32 | True | 337.762664 | 4672 | 14208 | False |
| plain_fd_fp64 | True | 32886.905115 | 5184 | 14464 | False |

## Stage E Primary (`E2_d64_rot_k100_clean_K128` vs `E3_corrupt_p025` @ `8 KiB / 16 KiB`)
| Arm | E2 MSE | E3 MSE | Prot MaxAbs (E2) | E4 Feasible | Peak B (E2) |
|---|---:|---:|---:|:---:|---:|
| block_ridge_proj | 4.95773 | 2.94160 | 0.00e+00 | True | 5216 |
| clipped_nlms_proj | 0.59970 | 0.80425 | 0.00e+00 | True | 1568 |
| diag_ridge_proj | 9.21559 | 3.80702 | 0.00e+00 | True | 2528 |
| frozen_w0 | 0.99544 | 0.99544 | 0.00e+00 | True | 576 |
| full_rls_ambient_diag | 0.00000 | 4.55023 | 5.02e-04 | True | 18816 |
| gsl_compass | 0.24908 | 0.86042 | 0.00e+00 | True | 10604 |
| nlms_proj | 0.43776 | 1.09922 | 0.00e+00 | True | 1568 |
| oracle_all_diag | 2.87317 | 3.18462 | 0.00e+00 | True | 544 |
| plain_fd_proj | 25405.07486 | 8053.90852 | 0.00e+00 | True | 14144 |
| reduced_packed_rls_fp32 | 0.00000 | 4.30936 | 0.00e+00 | False | 8648 |
| reduced_packed_rls_robust_fp32 | 0.01294 | 1.36883 | 0.00e+00 | False | 8648 |
| replay_robust_ridge_proj | 0.85998 | 1.24231 | 0.00e+00 | True | 3824 |
