# FROZEN EXPERIMENTAL DESIGN (`SBP-14 · FIREFLY XVI`)

- **Campaign:** `sbp-14-economics-of-learning-v01`
- **Freeze Timestamp (UTC):** `2026-12-03T08:42:24Z`
- **Status:** `FROZEN_PRE_EVAL` (`eval_unexposed_prior_to_freeze = True`)
- **DEV Seeds:** `[6111, 6222, 6333]` (`60` episodes/config)
- **Locked EVAL Families:** `{'F1': 57101, 'F2': 58202, 'F3': 59303, 'F4': 60404, 'F5': 61505}` (`120` paired episodes/cell)

## DEV-Selected Hyperparameters & Comparators
- **Stage B:** `{"adam": {"fails": 0, "lr": 0.03, "mean_mse": 0.026447, "opt": "adam", "stage": "StageB_DEV"}, "momentum": {"fails": 0, "lr": 0.005, "mean_mse": 0.021166, "opt": "momentum", "stage": "StageB_DEV"}, "rmsprop": {"fails": 0, "lr": 0.03, "mean_mse": 0.01349, "opt": "rmsprop", "stage": "StageB_DEV"}, "sgd": {"fails": 0, "lr": 0.03, "mean_mse": 0.034365, "opt": "sgd", "stage": "StageB_DEV"}}`
- **Stage C:** `{"trainable_residual_branch": {"arm": "trainable_residual_branch", "guard_or_stab_fails": 0, "lr": 0.01, "mean_mse_C2": 0.73998, "opt": "adam", "stage": "StageC_DEV"}, "trainable_shared_trunk": {"arm": "trainable_shared_trunk", "guard_or_stab_fails": 0, "lr": 0.01, "mean_mse_C2": 0.905431, "opt": "sgd", "stage": "StageC_DEV"}}`
- **Stage D:** `{"d1_lam": 0.99}`
- **Stage E:** `{"controller_cfg": {"hyst": 0, "window": 8}, "strongest_dev_ord": "threshold_breakeven"}`

## Frozen Source File SHA-256 Hashes
| File | SHA-256 |
|---|---|
| `src/build_sbp14_deliverables.py` | `e902d37a6baa979679fb62c4f90bce2dc835fbc57990d3785fe2c420a1eda394` |
| `src/calibrate_and_freeze.py` | `5d25bb11795a03cc69cf7b0a235217ef05212f410fcbbc6df58860f1b7f38787` |
| `src/run_xvi_eval_suite.py` | `0dbf69df54cf80f6fd64f6cf870c493f754c5c3964aed8bb0a68ac627265b667` |
| `src/sbp14_common.py` | `218455d74637d584da21561523d62a0d8c7ec895476a21f76dd7962ab790ab3f` |
| `src/stage0_and_stage_a.py` | `4c478bcab0000d6eba404c7da8929734861277595e5353fe6200d724822bce98` |
| `src/stage_b_optimizer_economics.py` | `6e4850be6fd2ffeefe5ba8b7428fbf77d6d1e717de4d990e2add8e7b45a85ba7` |
| `src/stage_c_adaptation_necessity.py` | `8d537f9b9570838a6da8fb8174cab680132e70a4206823bdde1ee47c18160486` |
| `src/stage_d_continuity_economics.py` | `9a667013e542feee5b9d12a133a5af3b7efcf3c4cd5a7097720ea50c5bc99d4c` |
| `src/stage_e_learning_economy.py` | `cd022cb62896860a601112643fe033c2ee9871639dedb56ead6632fcc3fd551d` |
