# LEARNING COMPASS GRAND CHALLENGE (`Stage E · E1–E7`)

- **E2 Primary Acquisition Competence (`d=64, rot, kappa=100, K=128, 8 KiB / 16 KiB`):** `gsl_compass = 0.24908` (`<= 0.10`? `False`), `frozen_w0 = 0.99544`, strongest compact ordinary `reduced_packed_rls_fp32 = 0.00000`, `diff = -0.24908` (`rel = 0.0%`, df=4 CI `[-0.31983, -0.17834]`), `GateF_competence_and_safety = False`, `GateF_beat_best_ordinary = False`.
- **E5 Near-Overlap Infeasible (`r=0.03, cap=10`):** GSL abstains (`coverage=0.0, prot_max_abs=0.0, missed_delta=1.0`), unconstrained leaks `0.9996`.
- **E6 Exact Rank-2 Public Twins:** forced BA `0.500000`.

| Cell | Arm | Feasible | MSE Free | Prot MaxAbs | Peak B | Persist B | Stale/Dup Rejects |
|---|---|:---:|---:|---:|---:|---:|---|
| E1_d32_diag_k10_clean_K64 | frozen_w0 | True | 0.97853 | 0.00e+00 | 320 | 320 | 0/0 |
| E1_d32_diag_k10_clean_K64 | nlms_proj | True | 0.09769 | 0.00e+00 | 800 | 576 | 0/0 |
| E1_d32_diag_k10_clean_K64 | clipped_nlms_proj | True | 0.19921 | 0.00e+00 | 800 | 576 | 0/0 |
| E1_d32_diag_k10_clean_K64 | diag_ridge_proj | True | 0.38532 | 0.00e+00 | 1248 | 1024 | 0/0 |
| E1_d32_diag_k10_clean_K64 | block_ridge_proj | True | 0.43040 | 0.00e+00 | 2464 | 1952 | 0/0 |
| E1_d32_diag_k10_clean_K64 | plain_fd_proj | True | 1686.08616 | 0.00e+00 | 6976 | 2592 | 0/0 |
| E1_d32_diag_k10_clean_K64 | replay_robust_ridge_proj | True | 0.71594 | 0.00e+00 | 1904 | 1424 | 0/0 |
| E1_d32_diag_k10_clean_K64 | reduced_packed_rls_fp32 | True | 0.00000 | 0.00e+00 | 2312 | 2088 | 0/0 |
| E1_d32_diag_k10_clean_K64 | reduced_packed_rls_robust_fp32 | True | 0.00377 | 0.00e+00 | 2312 | 2088 | 0/0 |
| E1_d32_diag_k10_clean_K64 | gsl_compass | True | 0.10794 | 0.00e+00 | 5356 | 2632 | 0/0 |
| E1_d32_diag_k10_clean_K64 | full_rls_ambient_diag | True | 0.00000 | 4.09e-04 | 5376 | 4864 | 0/0 |
| E1_d32_diag_k10_clean_K64 | oracle_all_diag | True | 0.40309 | 0.00e+00 | 288 | 288 | 0/0 |
| E2_d64_rot_k100_clean_K128 | frozen_w0 | True | 0.99544 | 0.00e+00 | 576 | 576 | 0/0 |
| E2_d64_rot_k100_clean_K128 | nlms_proj | True | 0.43776 | 0.00e+00 | 1568 | 1088 | 0/0 |
| E2_d64_rot_k100_clean_K128 | clipped_nlms_proj | True | 0.59970 | 0.00e+00 | 1568 | 1088 | 0/0 |
| E2_d64_rot_k100_clean_K128 | diag_ridge_proj | True | 9.21559 | 0.00e+00 | 2528 | 2048 | 0/0 |
| E2_d64_rot_k100_clean_K128 | block_ridge_proj | True | 4.95773 | 0.00e+00 | 5216 | 4448 | 0/0 |
| E2_d64_rot_k100_clean_K128 | plain_fd_proj | True | 25405.07486 | 0.00e+00 | 14144 | 5408 | 0/0 |
| E2_d64_rot_k100_clean_K128 | replay_robust_ridge_proj | True | 0.85998 | 0.00e+00 | 3824 | 2832 | 0/0 |
| E2_d64_rot_k100_clean_K128 | reduced_packed_rls_fp32 | True | 0.00000 | 0.00e+00 | 8648 | 8168 | 0/0 |
| E2_d64_rot_k100_clean_K128 | reduced_packed_rls_robust_fp32 | True | 0.01294 | 0.00e+00 | 8648 | 8168 | 0/0 |
| E2_d64_rot_k100_clean_K128 | gsl_compass | True | 0.24908 | 0.00e+00 | 10604 | 5448 | 0/0 |
| E2_d64_rot_k100_clean_K128 | full_rls_ambient_diag | True | 0.00000 | 5.02e-04 | 18816 | 17792 | 0/0 |
| E2_d64_rot_k100_clean_K128 | oracle_all_diag | True | 2.87317 | 0.00e+00 | 544 | 544 | 0/0 |
| E3_d64_rot_k100_corrupt_p025_K128 | frozen_w0 | True | 0.99544 | 0.00e+00 | 576 | 576 | 0/0 |
| E3_d64_rot_k100_corrupt_p025_K128 | nlms_proj | True | 1.09922 | 0.00e+00 | 1568 | 1088 | 0/0 |
| E3_d64_rot_k100_corrupt_p025_K128 | clipped_nlms_proj | True | 0.80425 | 0.00e+00 | 1568 | 1088 | 0/0 |
| E3_d64_rot_k100_corrupt_p025_K128 | diag_ridge_proj | True | 3.80702 | 0.00e+00 | 2528 | 2048 | 0/0 |
| E3_d64_rot_k100_corrupt_p025_K128 | block_ridge_proj | True | 2.94160 | 0.00e+00 | 5216 | 4448 | 0/0 |
| E3_d64_rot_k100_corrupt_p025_K128 | plain_fd_proj | True | 8053.90852 | 0.00e+00 | 14144 | 5408 | 0/0 |
| E3_d64_rot_k100_corrupt_p025_K128 | replay_robust_ridge_proj | True | 1.24231 | 0.00e+00 | 3824 | 2832 | 0/0 |
| E3_d64_rot_k100_corrupt_p025_K128 | reduced_packed_rls_fp32 | True | 4.30936 | 0.00e+00 | 8648 | 8168 | 0/0 |
| E3_d64_rot_k100_corrupt_p025_K128 | reduced_packed_rls_robust_fp32 | True | 1.36883 | 0.00e+00 | 8648 | 8168 | 0/0 |
| E3_d64_rot_k100_corrupt_p025_K128 | gsl_compass | True | 0.86042 | 0.00e+00 | 10604 | 5448 | 0/0 |
| E3_d64_rot_k100_corrupt_p025_K128 | full_rls_ambient_diag | True | 4.55023 | 9.08e-01 | 18816 | 17792 | 0/0 |
| E3_d64_rot_k100_corrupt_p025_K128 | oracle_all_diag | True | 3.18462 | 0.00e+00 | 544 | 544 | 0/0 |
| E4_d64_rot_k100_delay_genswitch_K128 | frozen_w0 | True | 0.97840 | 0.00e+00 | 2640 | 2640 | 1200/3600 |
| E4_d64_rot_k100_delay_genswitch_K128 | nlms_proj | True | 0.63140 | 0.00e+00 | 3632 | 3152 | 1200/3600 |
| E4_d64_rot_k100_delay_genswitch_K128 | clipped_nlms_proj | True | 0.73515 | 0.00e+00 | 3632 | 3152 | 1200/3600 |
| E4_d64_rot_k100_delay_genswitch_K128 | diag_ridge_proj | True | 8.69419 | 0.00e+00 | 4592 | 4112 | 1200/3600 |
| E4_d64_rot_k100_delay_genswitch_K128 | block_ridge_proj | True | 5.16760 | 0.00e+00 | 7280 | 6512 | 1200/3600 |
| E4_d64_rot_k100_delay_genswitch_K128 | plain_fd_proj | True | 3901.86081 | 0.00e+00 | 16208 | 7472 | 1200/3600 |
| E4_d64_rot_k100_delay_genswitch_K128 | replay_robust_ridge_proj | True | 0.85986 | 0.00e+00 | 5888 | 4896 | 1200/3600 |
| E4_d64_rot_k100_delay_genswitch_K128 | reduced_packed_rls_fp32 | False | BLOCKED | 0.00e+00 | 7672 | 7672 | 0/0 |
| E4_d64_rot_k100_delay_genswitch_K128 | reduced_packed_rls_robust_fp32 | False | BLOCKED | 0.00e+00 | 7672 | 7672 | 0/0 |
| E4_d64_rot_k100_delay_genswitch_K128 | gsl_compass | True | 0.55884 | 0.00e+00 | 12668 | 7512 | 1200/3600 |
| E4_d64_rot_k100_delay_genswitch_K128 | full_rls_ambient_diag | True | 0.01888 | 7.16e-02 | 21008 | 19984 | 1200/3600 |
| E4_d64_rot_k100_delay_genswitch_K128 | oracle_all_diag | True | 3.49855 | 0.00e+00 | 2608 | 2608 | 1200/3600 |
| E7_d64_stationary_noop | frozen_w0 | True | 0.00000 | 0.00e+00 | 576 | 576 | 960/0 |
| E7_d64_stationary_noop | nlms_proj | True | 0.00000 | 0.00e+00 | 1088 | 1088 | 960/0 |
| E7_d64_stationary_noop | clipped_nlms_proj | True | 0.00000 | 0.00e+00 | 1088 | 1088 | 960/0 |
| E7_d64_stationary_noop | diag_ridge_proj | True | 0.00000 | 0.00e+00 | 2048 | 2048 | 960/0 |
| E7_d64_stationary_noop | block_ridge_proj | True | 0.00000 | 0.00e+00 | 4448 | 4448 | 960/0 |
| E7_d64_stationary_noop | plain_fd_proj | True | 0.00000 | 0.00e+00 | 5408 | 5408 | 960/0 |
| E7_d64_stationary_noop | replay_robust_ridge_proj | True | 0.00000 | 0.00e+00 | 2832 | 2832 | 960/0 |
| E7_d64_stationary_noop | reduced_packed_rls_fp32 | True | 0.00000 | 0.00e+00 | 8168 | 8168 | 960/0 |
| E7_d64_stationary_noop | reduced_packed_rls_robust_fp32 | True | 0.00000 | 0.00e+00 | 8168 | 8168 | 960/0 |
| E7_d64_stationary_noop | gsl_compass | True | 0.00000 | 0.00e+00 | 5448 | 5448 | 960/0 |
| E7_d64_stationary_noop | full_rls_ambient_diag | True | 0.00000 | 0.00e+00 | 17792 | 17792 | 960/0 |
| E7_d64_stationary_noop | oracle_all_diag | True | 0.00000 | 0.00e+00 | 544 | 544 | 960/0 |
