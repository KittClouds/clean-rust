# FPI-00 Stage 0B.2B-I-CM — Compositional Pilot Execution Contract

- **Campaign:** `fpi-00-compositional-pilot-0b2bicm-v01`
- **Run ID:** `FPI-00-0B2BI-COMPOSITIONAL-V01`
- **Authorization:** `BOUNDED_COMPOSITIONAL_ACQUISITION_TRAIN_TUNE_ONLY`
- **Qualification:** `HOLD`
- **Science Lead:** Scientist 1 | **Operator:** Antigravity

## 1. Locked Experimental Matrix (`16` Principal Fits)

- **Factorial Arms (`2 x 2`):**
  - `M00`: Native `PlasticCTMFastPW64` query readout, query-only loss (`43,457` fixed params).
  - `M01`: Native query readout + offline training-only `C_omega: Linear(320, 15)` (`48,272` train / `43,457` eval).
  - `M10`: Compositional modular character/circular-convolution query readout (`C_omega` + `conv3`), query-only loss (`48,272` fixed params).
  - `M11`: Identical execution architecture to `M10` + offline auxiliary coefficient CE loss (`lambda_aux = 0.20` on full-rank `DEV_TRAIN` true `(w0..w3, b)`).
- **Support Branches (Paired Shared Rules & Union-Disjoint Queries, `k_supp = 8, k_qry = 16`):**
  - **Branch K:** Canonical `5` (`0, e0..e3`) + `3` distinct redundant non-canonical inputs (`rank = 5`), support presentation order randomized per episode.
  - **Branch R:** `8` arbitrary distinct non-canonical inputs (`rank = 5`), presentation order randomized.
- **Horizon & Seeds:** `2` seeds (`20261204`, `20261205`) × `300` optimizer updates × `batch_size = 36` (`10,800` episodes/fit, `AdamW lr=3e-3, wd=1e-4, clip=2.0`), descriptive checkpoints at `u60, u120, u240, u300` (`u300` primary).
- **Substrate & Query Policy Preservation:** Identical inherited `out_head` generates support-step predictions `p_src` before feedback across ALL 4 arms (`apply_P_delta_update`: `ETA_0_DEFAULT=0.35`, `LAMBDA_P=0.02`, `EPS=1e-4`, `Z_MIN_RAW=0.25`, `P_MAX=4.0`, `E_MAX=4.0`). Primary query policy uses independent query forks across ALL arms (`M00/M01` preserve current-query `M` blend and `T=4` recurrence from support-end clones; `M10/M11` use static `omega_probs` from `C_omega(s_end)` + exact `conv3`). `CI-B` recomputes `C_omega` after zeroing `P` while preserving `h_supp_end` and `M_supp_end`.
- **Non-Disclosure & Resource Cap:** `135` `DEV_TRAIN` rules for training, `27` opened `DEV_TUNE` rules for frozen evaluation, `54` `DEV_CONFIRM_0B2B` rules unmaterialized and untouched. Allocation cap `<= 2,800.0 CPU-s` (`CUDA_VISIBLE_DEVICES="-1"`, `2` threads, `BelowNormal`), `<= 2,048 MiB` inc RSS.
