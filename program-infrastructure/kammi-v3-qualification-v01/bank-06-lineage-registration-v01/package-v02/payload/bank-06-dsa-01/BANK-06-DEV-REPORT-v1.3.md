# BANK-06 (v1.3) · Authorized `TRAIN`/`DEV` Reconciliation & Readiness Report

**Status:** `DEV_V1_3_COMPLETE__TERMINAL_UNOPENED` (`terminal_splits_generated = false`, `terminal_partition_files_on_disk = 0`)
**Locked Hyperparameters (from `v1.2` CV):** `hidden_dim=128`, `depth=2`, `lr=1e-3`, `dropout=0.05`, `batch_size=512`

## 1. Original `v1.2` vs. Tie-Corrected `v1.2` vs. Retrained `v1.3` (`DEV`, `N = 256` clusters)

| Model | `v1.2` NLL (Ex) | `v1.3` NLL (Ex) | `v1.3` Concordance | `v1.2` `r_shock_all` (argsort) | `v1.2` `r_shock_A2` (tie-corr) | `v1.3` `r_shock_A2` (tie-corr) | `v1.3` `r_shock_gt0` |
|---|---:|---:|---:|---:|---:|---:|---:|
| `F_SimpleActionCond` | `0.3530` (`+0.1037`) | `0.3506` (`+0.1008`) | `0.9164` | `0.2000` | `0.6063` | `0.6070` | `0.7518` |
| `G_FlatActionMLP` | `0.2513` (`+0.0021`) | `0.2516` (`+0.0018`) | `0.9914` | `0.0177` | `0.4621` | `0.5213` | `0.7689` |
| `G_FactorizedPred` | `0.2510` (`+0.0017`) | `0.2515` (`+0.0017`) | `0.9927` | `0.1958` | `0.7651` | `0.8435` | `0.7929` |
| `Ab4_UnsignedEntropyOnly` | `0.2514` (`+0.0021`) | `0.2517` (`+0.0019`) | `0.9895` | `-0.0320` | `-0.0072` | `0.0530` | `0.2320` |

## 2. `DEFECT-02` Non-Crossing `[q05, q50, q95]` Realized $\Delta H_{\text{real}}$ Interval Diagnostics (`DEV`)

Exact analytical Bayes `[q05, q95]` coverage exceeds `93%` (`99.94%` overall / `99.74%` stochastic) due to 2-4 atom discrete point masses; models are trained via exact analytical expected pinball loss without artificial miscalibration.

| Slice | `G_Factorized` Pinball (Bayes) | Pinball Excess CI95 Upper | Analytical Cov (Bayes Cov) | Realized Cov | Mean Width (Bayes Width) | Crossings |
|---|---:|---:|---:|---:|---:|---:|
| `ALL` (`n=15792`) | `0.00814` (`0.00644`) | `+0.00189` | `0.9587` (`0.9995`) | `0.9590` | `0.1608` (`0.1361`) | `0` |
| `DETERMINISTIC_ONLY` (`n=12390`) | `0.00129` (`0.00000`) | `+0.00143` | `0.9667` (`1.0000`) | `0.9667` | `0.0252` (`0.0000`) | `0` |
| `STOCHASTIC_ONLY` (`n=3402`) | `0.03310` (`0.02988`) | `+0.00358` | `0.9296` (`0.9978`) | `0.9312` | `0.6545` (`0.6317`) | `0` |
| `A2_ONLY` (`n=1320`) | `0.02553` (`0.02189`) | `+0.00424` | `0.9418` (`0.9944`) | `0.9439` | `0.5551` (`0.5459`) | `0` |
- Terminal `A7`/`A8` max abs quantile error: `0.0` (`<= 1e-6`).

## 3. Regime-Stratified `DEV_TWIN_B` Verification (`N = 256` pairs)
- Regime counts (`canon_defeat` vs `perm_defeat`): `{'canon_defeat': {'R1_CleanTight': 44, 'R2_HighDefectOrAlias': 44, 'R3_BudgetTradeoff_Rich': 40}, 'perm_defeat': {'R1_CleanTight': 44, 'R2_HighDefectOrAlias': 44, 'R3_BudgetTradeoff_Rich': 40}}` (`exact_match = True`).
- `v1.2` unstratified `DEV_TWIN_B`: diff CI `[-0.00640, +0.00089]`, AUC `0.4767` (`[0.4682, 0.4849]`).
- **`v1.3` stratified `DEV_TWIN_B`:** diff CI `[-0.00303, +0.00621]`, AUC **`0.4973`** (`[0.4857, 0.5084]`).
- **Claim Ceiling Preserved:** Zero detected asymmetry/leakage under this probe is NOT a mathematical proof that every conceivable leakage pathway is eliminated.

## 4. `G-BANK06-06 v1.3` Policy-Frontier Feasibility & `DEV` Dry-Run 9-Gate Receipt
- `G_Factorized_ClosedLoop` on `DEV`: `FC = 0.0000` (Wilson 95% `[0.0000, 0.0148]`), `VC = 0.8359`, `U = 0.8321` (`+ 0.6929` vs `D2`, `p = 0.00020`).
- Analytical `v1.2` infeasibility preserved: `34/256` (`13.28%`) clusters physically `VerificationUnavailable` (oracle ceiling `86.72%`, `v1.2` required `89.64%`).
- `DEV` dry-run `score_terminal_gates.py` all-9-gates result: **`True`** (`dry_run_mode = true`, `terminal_splits_opened = false`).

## 5. Preserved Negative Data & Stop Boundary
- **`Ab4_UnsignedEntropyOnly`** intentionally suppresses positive entropy shocks (`r_shock_A2` near/below 0) while preserving near-Bayes outcome NLL (`G-BANK06-05` negative control).
- **`r_shock_ALL` vs `r_shock_A2`:** `~78.2%` of `(state, action)` forks have deterministic `delta_H_real`, so tiny neural jitter around `0.0` lowers all-row rank correlation relative to `A2`/stochastic rows even under exact average-rank tie handling; both are reported side-by-side.
- **`ND-BANK06-V13-01` (`P2b` `scan_tokens` OOD Cost Extrapolation):** On `P2b` risk sensitivity (`A1_pi1`), `G_FactorizedPred v1.3` achieves `r = 0.7596` (`>= 0.70`, mean pred `+0.0537` vs Bayes `+0.1206`); however, on `1.4x` `known_total_tokens` cost extrapolation (`A2_pi3`), both `v1.2` (`r = -0.6060`) and `v1.3` (`r = -0.6705`) fail to extrapolate linearly (`mean_pred = +11.1` vs Bayes `+940.4`) due to `log1p(known_total_tokens)/10` input compression.
- **Terminal partitions (`P1..P4`, `TWIN_A_TERMINAL`, `TWIN_B_TERMINAL`):** `0` generated, `0` files on disk, `0` clusters opened.
