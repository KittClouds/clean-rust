# FPI-00 Stage 0B.2B-I-CM — Negative Data, Failures & Resource Ledger

## 1. Scientific Negative Findings (`FPI-00-0B2BI-COMPOSITIONAL-V01`)

1. **Complete Failure on Arbitrary Informative Rank-`5` Support (`Branch R`, `Decision F`):** Across ALL `8` models trained directly on arbitrary `B2` support (`R_M00..R_M11` × 2 seeds), accuracy on `TUNE_R` stays at uniform chance (**`0.3247–0.3403`**, CLL `1.0987–1.1090`), joint coefficient recovery <= `0.0185`, and `P` causal utility <= `0.0006` nats. Furthermore, `K_M11` models that reach `0.6343 / 0.5515` on canonical `TUNE_K` drop immediately to **`0.3328 / 0.3374`** on `TUNE_R` (**`Decision C`**). Without an adaptive algebraic elimination substrate, gradient descent over `W64` + rank-1 fast weights did not induce arbitrary basis Gaussian elimination.
2. **Compositional Readout Alone (`M10`) Fails Screens (`Decision B` Needed):** Without `lambda_aux = 0.20` coefficient supervision, `K_M10` remains below the `>= 0.45` screen (`0.4149` `s20261204`, `0.3252` `s20261205`) because `softmax(C_omega)` near `[1/3, 1/3, 1/3]` sits near a symmetric fixed point of ternary `conv3` (`~40x` weaker initial `w_e` gradients).
3. **Native Execution Bottleneck (`M01`, `Decision D`):** Even when `C_omega` recovers `96.3–100.0%` of intercept `b` (`mean_coeff = 0.515 / 0.496`), `K_M01` native `out_head` caps at `0.3947 / 0.3941` acc (`1.0764 / 1.0738` CLL).
4. **Canonical Residual Deficit (`K_M11` `0.6343 / 0.5515` vs Oracle `1.0000`):** Remaining errors trace upstream to support-order decay / incomplete `(w0..w3)` identification (`joint_omega_exact = 0.4444 / 0.3333`; permutation TV diff `0.0759 / 0.0715`), plus missing `chi(q)` joint dependency representation on rank-`4` coupled constraints (`Gate 12`).

## 2. Failed Development Runs & Honest Resource Billing ([RESOURCE-LEDGER.jsonl](file:///c:/code%20land/clean-rust/experiments/fpi-00-compositional-pilot-0b2bicm-v01/RESOURCE-LEDGER.jsonl))

- **Failed Dev Attempt 1 (`task-3824`, `run_0b2bicm_gate00_08.py`):** Gate 04 finite-diff relative threshold sensitivity on near-zero denoised entries (`|fd| > 1e-6` -> changed cleanly to `|fd| > 1e-4` with `abs < 1e-7`) — billed **`3.0 CPU-s`**.
- **Failed Dev Attempt 2 (`task-3847`, `run_0b2bicm_pilot.py`):** `TypeError` calling `torch.linalg.norm(res_g["s_end"].grad)` on `K_M00_s20261204` (`s_end` is unused by `M00` native head, so `.grad` is `None`) — billed **`62.0 CPU-s`** (rerun fresh cleanly after guarding `.grad`).
- **Host RAM Note:** Peak process-tree incremental RSS stayed low at **`155.32 MiB`** (`<< 2,048 MiB` cap); one transient background OS dip during `Fit_R_M01_s20261204` brought host available RAM momentarily to `739.55 MiB`, recovering to `3,087–5,387 MiB` on all subsequent phases.
- **Grand Total Billed:** **`1,065.9064 / 2,800.0 CPU-s`** (`1,734.0936 CPU-s` unused).
