# TRANSIT · GREENFIELD I · Information Geometry, Woodbury Posterior & Budgeted Selection

## 1. Empirical Channel Noise `Omega_hat` vs Synthetic Diagonal `I - s^2`

| Dataset / Channel | CCA Top-2 `s` | Emp Residual Diag Top-2 | Theoretical `1 - s^2` Top-2 | Off-Diag Norm Ratio | Diag Relative Mismatch |
| --- | --- | --- | --- | --- | --- |
| `h0_scale:ast_sibling` (Gemma) | `[0.3036875885673024, 0.2725328051673754]` | `[0.2354, 0.2013]` | `[0.9078, 0.9257]` | **0.3181** | **0.8774** |
| `factorial:root->impl` (Gemma) | `[0.6187432991435662, 0.5621962272247433]` | `[0.011, 0.008]` | `[0.6172, 0.6839]` | **0.4825** | **0.9173** |

**Finding:** Synthetic `I - s^2` overstates marginal error variance and ignores substantial off-diagonal cross-mode covariance (`0.318..0.483`). Real Transit Fisher bookkeeping must estimate out-of-fold empirical residual covariance `Omega_hat`.

## 2. Pass III Verification & Non-Submodular Target `MSE_L`

- **Rust `test_p3_01_p3_02` (`D = 64, r = 12`):** Woodbury implicit posterior `Sigma_post` matches explicit `(alpha I + U^T U)^{-1}` and logdet MI to `< 1e-12` (`99.6 us` dual solve at `768D, r=16`).
- **Non-submodular `MSE_L` (`P3-03`):** First partner probe yields `0.009804` target reduction; second partner probe unlocks `0.656863` (`is_supermodular = True`).
- **Subset selection (`P3-04`, 80 random `6D`, 8-candidate, budget-5 trials):** Mean greedy/exhaustive MI ratio = **0.98657** (min `0.90964`, exact optimum `50/80`).

## 3. Real Multi-Probe Budgeted Selection (`factorial`, `budget = 3.5`, `N_te = 87`)

- Greedy `Delta I / c` and Greedy `Delta MSE_L / c` both reach **`MI = 11.366` (`99.3%` of exhaustive `11.441`)** on predicted Fisher precision.
- **Crucial empirical negative caveat:** Naive independent probe summation increases realized test `emp_mse_L` (`0.00575` single probe -> `0.00601` stacked) because same-entity role probes share correlated entity residuals (`rho ~ 0.97..0.99`), proving joint GLS noise accounting is mandatory before stacking probes.
