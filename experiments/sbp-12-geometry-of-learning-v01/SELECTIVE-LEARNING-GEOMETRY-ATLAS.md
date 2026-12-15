# SELECTIVE LEARNING GEOMETRY ATLAS (`Stage D1–D4`)

- **Gate D (`D1_d16_r0.30_T100` `trust_region_backtrack` vs `unconstrained_nlms`):** `PASS=False` (exact anchor drift `0.00e+00 <= 1e-8`, target diff upper `+0.199645 <= 0.02`, protected MSE reduction `+0.056875`, df=4 CI `[0.056875, 0.056875]`).

| Cell | Arm | Tgt MSE | Prot Mean | Prot Peak | Prot MaxAbs | Cov | Path Len |
|---|---|---:|---:|---:|---:|---:|---:|
| D1_d16_r1.00_T100 | unconstrained_nlms | 0.0000 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 99.50 |
| D1_d16_r1.00_T100 | penalty_anchor | 0.0001 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 97.56 |
| D1_d16_r1.00_T100 | anchor_replay_sgd | 0.0000 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 99.50 |
| D1_d16_r1.00_T100 | null_projection_lms | 0.0000 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 99.50 |
| D1_d16_r1.00_T100 | metric_h_constrained | 0.0000 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 99.50 |
| D1_d16_r1.00_T100 | trust_region_backtrack | 0.0000 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 99.50 |
| D1_d16_r1.00_T100 | robust_uncertainty_anchor | 0.0000 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 99.50 |
| D1_d16_r0.30_T100 | unconstrained_nlms | 0.0000 | 0.0569 | 0.0569 | 4.77e-01 | 1.000 | 99.50 |
| D1_d16_r0.30_T100 | penalty_anchor | 0.1325 | 0.0001 | 0.0002 | 3.15e-02 | 1.000 | 100.00 |
| D1_d16_r0.30_T100 | anchor_replay_sgd | 0.2269 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 15.70 |
| D1_d16_r0.30_T100 | null_projection_lms | 0.1450 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 100.00 |
| D1_d16_r0.30_T100 | metric_h_constrained | 0.1450 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 100.00 |
| D1_d16_r0.30_T100 | trust_region_backtrack | 0.1996 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 66.87 |
| D1_d16_r0.30_T100 | robust_uncertainty_anchor | 0.1450 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 100.00 |
| D1_d16_r0.10_T100 | unconstrained_nlms | 0.0000 | 0.0619 | 0.0619 | 4.97e-01 | 1.000 | 99.50 |
| D1_d16_r0.10_T100 | penalty_anchor | 0.1508 | 0.0011 | 0.0024 | 9.80e-02 | 1.000 | 100.00 |
| D1_d16_r0.10_T100 | anchor_replay_sgd | 0.2475 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 5.03 |
| D1_d16_r0.10_T100 | null_projection_lms | 0.2050 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 100.00 |
| D1_d16_r0.10_T100 | metric_h_constrained | 0.2050 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 100.00 |
| D1_d16_r0.10_T100 | trust_region_backtrack | 0.2177 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 66.64 |
| D1_d16_r0.10_T100 | robust_uncertainty_anchor | 0.2050 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 100.00 |
| D1_d16_r0.03_T100 | unconstrained_nlms | 0.0000 | 0.0624 | 0.0624 | 5.00e-01 | 1.000 | 99.50 |
| D1_d16_r0.03_T100 | penalty_anchor | 0.0610 | 0.0146 | 0.0153 | 2.47e-01 | 1.000 | 88.38 |
| D1_d16_r0.03_T100 | anchor_replay_sgd | 0.2498 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 1.50 |
| D1_d16_r0.03_T100 | null_projection_lms | 0.2354 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 100.00 |
| D1_d16_r0.03_T100 | metric_h_constrained | 0.2354 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 100.00 |
| D1_d16_r0.03_T100 | trust_region_backtrack | 0.2500 | 0.0000 | 0.0000 | 0.00e+00 | 0.000 | 0.00 |
| D1_d16_r0.03_T100 | robust_uncertainty_anchor | 0.2354 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 100.00 |
| D1_d16_r0.00_T100 | unconstrained_nlms | 0.0000 | 0.0625 | 0.0625 | 5.00e-01 | 1.000 | 99.50 |
| D1_d16_r0.00_T100 | penalty_anchor | 0.0637 | 0.0153 | 0.0155 | 2.49e-01 | 1.000 | 49.26 |
| D1_d16_r0.00_T100 | anchor_replay_sgd | 0.2500 | 0.0000 | 0.0000 | 0.00e+00 | 0.000 | 0.00 |
| D1_d16_r0.00_T100 | null_projection_lms | 0.2500 | 0.0000 | 0.0000 | 0.00e+00 | 0.000 | 0.00 |
| D1_d16_r0.00_T100 | metric_h_constrained | 0.2500 | 0.0000 | 0.0000 | 0.00e+00 | 0.000 | 0.00 |
| D1_d16_r0.00_T100 | trust_region_backtrack | 0.2500 | 0.0000 | 0.0000 | 0.00e+00 | 0.000 | 0.00 |
| D1_d16_r0.00_T100 | robust_uncertainty_anchor | 0.2500 | 0.0000 | 0.0000 | 0.00e+00 | 0.000 | 0.00 |
| D2_d32_rot_r0.30_T100 | unconstrained_nlms | 0.0000 | 0.0569 | 0.0569 | 4.77e-01 | 1.000 | 99.50 |
| D2_d32_rot_r0.30_T100 | penalty_anchor | 0.1325 | 0.0001 | 0.0002 | 3.15e-02 | 1.000 | 100.00 |
| D2_d32_rot_r0.30_T100 | anchor_replay_sgd | 0.2269 | 0.0000 | 0.0000 | 2.22e-16 | 1.000 | 15.70 |
| D2_d32_rot_r0.30_T100 | null_projection_lms | 0.1450 | 0.0000 | 0.0000 | 1.97e-15 | 1.000 | 100.00 |
| D2_d32_rot_r0.30_T100 | metric_h_constrained | 0.1480 | 0.0000 | 0.0000 | 4.59e-15 | 1.000 | 100.00 |
| D2_d32_rot_r0.30_T100 | trust_region_backtrack | 0.1996 | 0.0000 | 0.0000 | 1.03e-15 | 1.000 | 66.87 |
| D2_d32_rot_r0.30_T100 | robust_uncertainty_anchor | 0.1450 | 0.0000 | 0.0000 | 1.97e-15 | 1.000 | 100.00 |
| D2_d16_r0.30_T500 | unconstrained_nlms | 0.0000 | 0.0569 | 0.0569 | 4.77e-01 | 1.000 | 499.50 |
| D2_d16_r0.30_T500 | penalty_anchor | 0.1325 | 0.0001 | 0.0002 | 3.15e-02 | 1.000 | 500.00 |
| D2_d16_r0.30_T500 | anchor_replay_sgd | 0.2270 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 78.53 |
| D2_d16_r0.30_T500 | null_projection_lms | 0.1450 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 500.00 |
| D2_d16_r0.30_T500 | metric_h_constrained | 0.1450 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 500.00 |
| D2_d16_r0.30_T500 | trust_region_backtrack | 0.1999 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 333.53 |
| D2_d16_r0.30_T500 | robust_uncertainty_anchor | 0.1450 | 0.0000 | 0.0000 | 0.00e+00 | 1.000 | 500.00 |
| D4_d16_r0.30_noisy0.02_T100 | unconstrained_nlms | 0.0000 | 0.0569 | 0.0569 | 4.77e-01 | 1.000 | 99.50 |
| D4_d16_r0.30_noisy0.02_T100 | penalty_anchor | 0.1325 | 0.0001 | 0.0003 | 4.15e-02 | 1.000 | 100.00 |
| D4_d16_r0.30_noisy0.02_T100 | anchor_replay_sgd | 0.2269 | 0.0000 | 0.0000 | 1.07e-02 | 1.000 | 15.72 |
| D4_d16_r0.30_noisy0.02_T100 | null_projection_lms | 0.1449 | 0.0000 | 0.0000 | 1.09e-02 | 1.000 | 100.00 |
| D4_d16_r0.30_noisy0.02_T100 | metric_h_constrained | 0.1450 | 0.0000 | 0.0000 | 1.09e-02 | 1.000 | 100.00 |
| D4_d16_r0.30_noisy0.02_T100 | trust_region_backtrack | 0.1996 | 0.0000 | 0.0000 | 1.10e-02 | 1.000 | 66.81 |
| D4_d16_r0.30_noisy0.02_T100 | robust_uncertainty_anchor | 0.1458 | 0.0000 | 0.0000 | 1.09e-02 | 0.992 | 99.17 |
