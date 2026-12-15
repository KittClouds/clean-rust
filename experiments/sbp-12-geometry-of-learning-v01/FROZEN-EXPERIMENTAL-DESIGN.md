# FROZEN EXPERIMENTAL DESIGN (`PRE-EVAL LOCKED`)

- **Campaign:** `sbp-12-geometry-of-learning-v01`
- **Frozen Timestamp (UTC):** `2026-12-03T04:33:27Z`
- **Exposure Status:** `UNEXPOSED_PRE_EVAL`
- **Primary Compact Envelope:** `8192 B` persistent / `16384 B` peak (`T8K`).
- **Statistical Contract:** `n=5` structural families (`F1..F5 x 24 = 120` eps/cell), `df=4`, two-sided `t=2.776445`, one-sided `t=2.131847`.

## Cryptographic Hashes of All Executable Stage Sources (`SHA-256`)
| File | SHA-256 |
|---|---|
| `src/build_sbp12_deliverables.py` | `bbae635174542db885381abac98ab86ec3491b89ae31d44bf3ed9a50b0360720` |
| `src/calibrate_and_freeze.py` | `50169cd56d56d9f82ef0a4ee737b8795a9ffcb973664cb1e3769b39bd2146d55` |
| `src/sbp12_common.py` | `7adc556e17bca3bc84bb0d5938a7575e14deacf85313b20143ad93a5272d9a2d` |
| `src/sbp12_learners.py` | `0b5d8cebd30d107f61271a3f0e832de09c37cd6f3ece2f342eac78e929d00423` |
| `src/stage0_sbp12.py` | `ece448c026fd8fd126b75983a9bbb19e778ed4f2413f87cd679191a5fedea667` |
| `src/stage_a_exact_geometry.py` | `5f23b2a890136b901ad9c0091440b788b50a00ad463b67e1357d229ba678933f` |
| `src/stage_b_compact_geometry.py` | `aa3f92a997f411a27f3a0d43e755936a3c511e91aac44103e392413eceec26ee` |
| `src/stage_c_credit_geometry.py` | `5dca64b0a12c906076802b32b9e7a79b4791137d5d2ea8102b035c5aa29eaede` |
| `src/stage_d_selective_plasticity.py` | `8be83d210ff35fedadafc10cd0331051b67b528b78f961528fd533ec5595dffe` |
| `src/stage_e_learning_compass.py` | `d352494b23e01f2634c286fd58650a1aaa4a626dd8ae092fe6cd4129aab9e02f` |

## DEV-Selected Stage B (`T8K, d=64`) Configs
| Arm | Feasible | Selected Config | DEV MSE | Persist B | Peak B |
|---|:---:|---|---:|---:|---:|
| `frozen_zero` | True | `{}` | 0.982138 | 32 | 32 |
| `nlms` | True | `{"eta": 1.0}` | 0.343676 | 576 | 1088 |
| `adagrad` | True | `{"eta": 0.05}` | 0.432702 | 1088 | 2112 |
| `diag_ridge` | True | `{"alpha": 1.0}` | 1.843577 | 1600 | 2112 |
| `block_ridge_fp64` | True | `{"bsize": 8, "alpha": 1.0}` | 1.693287 | 5184 | 6208 |
| `plain_fd_fp64` | True | `{"r": 4, "alpha": 1.0}` | 35797.725601 | 5184 | 14464 |
| `plain_fd_fp32` | True | `{"r": 8, "alpha": 1.0}` | 4827.052192 | 4672 | 14208 |
| `dc_fd_fp64` | True | `{"r": 4, "alpha": 1.0}` | 1.465015 | 5696 | 14976 |
| `dc_fd_fp32` | True | `{"r": 8, "alpha": 1.0}` | 0.530078 | 4928 | 14464 |
| `dc_fd_metric_proj` | True | `{"r": 5, "cap_m": 12, "reg": 0.01, "dtype": "fp32"}` | 0.090055 | 6256 | 13044 |
| `bounded_replay_cg_fp64` | True | `{"cap_m": 8, "cg_iters": 4, "alpha": 0.01}` | 0.151721 | 4800 | 6912 |
| `bounded_replay_cg_fp32` | True | `{"cap_m": 16, "cg_iters": 4, "alpha": 0.01}` | 0.092976 | 4544 | 5632 |
| `packed_exact_rls_fp32` | False | `{"alpha": 0.001}` | None | - | - |
| `packed_exact_rls_fp64` | False | `{"alpha": 0.001}` | None | - | - |
| `full_rls_ref_fp64` | True | `{"alpha": 0.001}` | 0.0 | 17216 | 18240 |
| `oracle_known_Q_diag` | True | `{"alpha": 1.0}` | 1.813667 | 0 | 0 |

## DEV-Selected Stage E (`8 KiB / 16 KiB` w/ Queue) Configs
| Arm | Feasible | Selected Config | DEV MSE | Persist B | Peak B |
|---|:---:|---|---:|---:|---:|
| `frozen_w0` | True | `{}` | 0.988879 | 576 | 576 |
| `nlms_proj` | True | `{"eta": 1.0}` | 0.316715 | 1088 | 1568 |
| `clipped_nlms_proj` | True | `{"eta": 0.5, "clip": 1.0}` | 0.590624 | 1088 | 1568 |
| `diag_ridge_proj` | True | `{"alpha": 1.0}` | 0.987951 | 2048 | 2528 |
| `block_ridge_proj` | True | `{"bsize": 6, "alpha": 1.0}` | 0.968084 | 4448 | 5216 |
| `plain_fd_proj` | True | `{"r": 4, "alpha": 1.0, "dtype": "fp64"}` | 9976.742682 | 5408 | 14144 |
| `replay_robust_ridge_proj` | True | `{"cap_m": 8, "cg_iters": 16, "alpha": 0.1, "c": 0.5, "dtype": "fp32"}` | 0.994956 | 2832 | 3824 |
| `reduced_packed_rls_fp32` | True | `{"alpha": 0.001}` | 0.0 | 8168 | 8648 |
| `reduced_packed_rls_robust_fp32` | True | `{"alpha": 1.0, "c": 0.5}` | 0.408378 | 8168 | 8648 |
| `gsl_compass` | True | `{"r": 4, "cap_m": 10, "reg": 0.05, "eta": 0.15, "c": 0.5, "kacz": true, "dtype": "fp32"}` | 0.516685 | 5448 | 10604 |
| `full_rls_ambient_diag` | True | `{"alpha": 0.01}` | 3e-06 | 17792 | 18816 |
| `oracle_all_diag` | True | `{"alpha": 0.01}` | 1.090514 | 544 | 544 |
