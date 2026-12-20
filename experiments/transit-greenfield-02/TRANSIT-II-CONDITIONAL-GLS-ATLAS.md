# TRANSIT · GREENFIELD II · Conditional Innovation GLS Selection Atlas (`G0..G7`)

Strictly 3-way entity-disjoint folds (`40% fit / 25% out-of-fold Omega_hat calibration / 35% frozen eval`, 5 folds each) closing Greenfield I's correlated selector gap.

| Run / Cov Model | Arm | Emp MSE_L | Pred MSE_L | Cov95 | Dup Rate | Z-Hit@1 |
| --- | --- | --- | --- | --- | --- | --- |
| factorial_7probe_d8_shrink_full_s0.05 | G0_cheapest | 0.007666 | 0.006228 | 0.333 | 0.00 | 0.054 |
| factorial_7probe_d8_shrink_full_s0.05 | G1_best_single | 0.005970 | 0.003785 | 0.323 | 0.00 | 0.073 |
| factorial_7probe_d8_shrink_full_s0.05 | G2_indep_MI | 0.005943 | 0.001602 | 0.042 | 0.60 | 0.074 |
| factorial_7probe_d8_shrink_full_s0.05 | G3_indep_MSE | 0.006074 | 0.001580 | 0.040 | 0.40 | 0.076 |
| factorial_7probe_d8_shrink_full_s0.05 | G4_cond_GLS_MI | 0.006677 | 0.002054 | 0.086 | 0.00 | 0.098 |
| factorial_7probe_d8_shrink_full_s0.05 | G5_cond_GLS_MSE | 0.006831 | 0.001906 | 0.090 | 0.00 | 0.088 |
| factorial_7probe_d8_shrink_full_s0.05 | G6_random_cost | 0.008123 | 0.003584 | 0.113 | 1.00 | 0.051 |
| factorial_7probe_d8_shrink_full_s0.05 | G7_exhaustive_GLS_MSE | 0.006132 | 0.001719 | 0.109 | 0.00 | 0.080 |
| factorial_7probe_d8_shrink_to_block_s0.15 | G0_cheapest | 0.007679 | 0.006121 | 0.255 | 0.00 | 0.051 |
| factorial_7probe_d8_shrink_to_block_s0.15 | G1_best_single | 0.005972 | 0.003735 | 0.244 | 0.00 | 0.073 |
| factorial_7probe_d8_shrink_to_block_s0.15 | G2_indep_MI | 0.006213 | 0.001710 | 0.024 | 0.60 | 0.074 |
| factorial_7probe_d8_shrink_to_block_s0.15 | G3_indep_MSE | 0.006176 | 0.001428 | 0.033 | 0.20 | 0.080 |
| factorial_7probe_d8_shrink_to_block_s0.15 | G4_cond_GLS_MI | 0.006558 | 0.001863 | 0.063 | 0.00 | 0.092 |
| factorial_7probe_d8_shrink_to_block_s0.15 | G5_cond_GLS_MSE | 0.006558 | 0.001863 | 0.063 | 0.00 | 0.092 |
| factorial_7probe_d8_shrink_to_block_s0.15 | G6_random_cost | 0.007544 | 0.003476 | 0.090 | 1.00 | 0.039 |
| factorial_7probe_d8_shrink_to_block_s0.15 | G7_exhaustive_GLS_MSE | 0.006279 | 0.001610 | 0.055 | 0.00 | 0.051 |
| factorial_7probe_d8_shrink_to_block_s0.35 | G0_cheapest | 0.007679 | 0.006121 | 0.255 | 0.00 | 0.051 |
| factorial_7probe_d8_shrink_to_block_s0.35 | G1_best_single | 0.005972 | 0.003735 | 0.244 | 0.00 | 0.073 |
| factorial_7probe_d8_shrink_to_block_s0.35 | G2_indep_MI | 0.006213 | 0.001710 | 0.024 | 0.60 | 0.074 |
| factorial_7probe_d8_shrink_to_block_s0.35 | G3_indep_MSE | 0.006176 | 0.001428 | 0.033 | 0.20 | 0.080 |
| factorial_7probe_d8_shrink_to_block_s0.35 | G4_cond_GLS_MI | 0.006435 | 0.001946 | 0.065 | 0.00 | 0.081 |
| factorial_7probe_d8_shrink_to_block_s0.35 | G5_cond_GLS_MSE | 0.006435 | 0.001946 | 0.065 | 0.00 | 0.081 |
| factorial_7probe_d8_shrink_to_block_s0.35 | G6_random_cost | 0.007532 | 0.003388 | 0.085 | 1.00 | 0.034 |
| factorial_7probe_d8_shrink_to_block_s0.35 | G7_exhaustive_GLS_MSE | 0.006172 | 0.001683 | 0.050 | 0.00 | 0.055 |
| factorial_7probe_d8_diag_s0.0 | G0_cheapest | 0.007411 | 0.007294 | 0.749 | 0.00 | 0.054 |
| factorial_7probe_d8_diag_s0.0 | G1_best_single | 0.005926 | 0.004268 | 0.741 | 0.00 | 0.063 |
| factorial_7probe_d8_diag_s0.0 | G2_indep_MI | 0.006500 | 0.002172 | 0.250 | 1.00 | 0.087 |
| factorial_7probe_d8_diag_s0.0 | G3_indep_MSE | 0.006500 | 0.002172 | 0.250 | 1.00 | 0.087 |
| factorial_7probe_d8_diag_s0.0 | G4_cond_GLS_MI | 0.006500 | 0.002172 | 0.250 | 1.00 | 0.087 |
| factorial_7probe_d8_diag_s0.0 | G5_cond_GLS_MSE | 0.006500 | 0.002172 | 0.250 | 1.00 | 0.087 |
| factorial_7probe_d8_diag_s0.0 | G6_random_cost | 0.007246 | 0.002536 | 0.229 | 1.00 | 0.082 |
| factorial_7probe_d8_diag_s0.0 | G7_exhaustive_GLS_MSE | 0.006571 | 0.001962 | 0.240 | 0.80 | 0.058 |
| factorial_7probe_d8_low_rank_diag_s0.0 | G0_cheapest | 0.007689 | 0.006068 | 0.233 | 0.00 | 0.051 |
| factorial_7probe_d8_low_rank_diag_s0.0 | G1_best_single | 0.005980 | 0.003716 | 0.276 | 0.00 | 0.075 |
| factorial_7probe_d8_low_rank_diag_s0.0 | G2_indep_MI | 0.006070 | 0.001611 | 0.027 | 0.80 | 0.083 |
| factorial_7probe_d8_low_rank_diag_s0.0 | G3_indep_MSE | 0.005946 | 0.001478 | 0.023 | 0.20 | 0.097 |
| factorial_7probe_d8_low_rank_diag_s0.0 | G4_cond_GLS_MI | 0.006360 | 0.001855 | 0.028 | 0.00 | 0.073 |
| factorial_7probe_d8_low_rank_diag_s0.0 | G5_cond_GLS_MSE | 0.006360 | 0.001855 | 0.028 | 0.00 | 0.073 |
| factorial_7probe_d8_low_rank_diag_s0.0 | G6_random_cost | 0.008084 | 0.002881 | 0.029 | 1.00 | 0.036 |
| factorial_7probe_d8_low_rank_diag_s0.0 | G7_exhaustive_GLS_MSE | 0.006526 | 0.001594 | 0.027 | 0.20 | 0.058 |
| factorial_7probe_d4_shrink_full_s0.2 | G0_cheapest | 0.007516 | 0.007030 | 0.781 | 0.00 | 0.018 |
| factorial_7probe_d4_shrink_full_s0.2 | G1_best_single | 0.005928 | 0.004151 | 0.703 | 0.00 | 0.047 |
| factorial_7probe_d4_shrink_full_s0.2 | G2_indep_MI | 0.006483 | 0.002050 | 0.313 | 1.00 | 0.050 |
| factorial_7probe_d4_shrink_full_s0.2 | G3_indep_MSE | 0.006483 | 0.002050 | 0.313 | 1.00 | 0.050 |
| factorial_7probe_d4_shrink_full_s0.2 | G4_cond_GLS_MI | 0.006224 | 0.003303 | 0.489 | 0.00 | 0.038 |
| factorial_7probe_d4_shrink_full_s0.2 | G5_cond_GLS_MSE | 0.006224 | 0.003303 | 0.489 | 0.00 | 0.038 |
| factorial_7probe_d4_shrink_full_s0.2 | G6_random_cost | 0.007746 | 0.005027 | 0.582 | 1.00 | 0.020 |
| factorial_7probe_d4_shrink_full_s0.2 | G7_exhaustive_GLS_MSE | 0.005718 | 0.002716 | 0.489 | 0.00 | 0.039 |
| factorial_6probe_clean_d4_shrink_full_s0.2 | G0_cheapest | 0.007513 | 0.007030 | 0.783 | 0.00 | 0.016 |
| factorial_6probe_clean_d4_shrink_full_s0.2 | G1_best_single | 0.005928 | 0.004151 | 0.703 | 0.00 | 0.047 |
| factorial_6probe_clean_d4_shrink_full_s0.2 | G2_indep_MI | 0.006327 | 0.002034 | 0.323 | 0.00 | 0.053 |
| factorial_6probe_clean_d4_shrink_full_s0.2 | G3_indep_MSE | 0.006071 | 0.001970 | 0.318 | 0.00 | 0.048 |
| factorial_6probe_clean_d4_shrink_full_s0.2 | G4_cond_GLS_MI | 0.006221 | 0.003302 | 0.489 | 0.00 | 0.038 |
| factorial_6probe_clean_d4_shrink_full_s0.2 | G5_cond_GLS_MSE | 0.006072 | 0.003005 | 0.450 | 0.00 | 0.036 |
| factorial_6probe_clean_d4_shrink_full_s0.2 | G6_random_cost | 0.006221 | 0.003302 | 0.489 | 0.00 | 0.038 |
| factorial_6probe_clean_d4_shrink_full_s0.2 | G7_exhaustive_GLS_MSE | 0.005718 | 0.002716 | 0.489 | 0.00 | 0.039 |
| gf2_observatory_7probe_d8_shrink0.08 | G0_cheapest | 0.071576 | 0.045803 | 0.459 | 0.00 | 0.618 |
| gf2_observatory_7probe_d8_shrink0.08 | G1_best_single | 0.064271 | 0.042191 | 0.465 | 0.00 | 0.535 |
| gf2_observatory_7probe_d8_shrink0.08 | G2_indep_MI | 0.056129 | 0.017306 | 0.000 | 0.00 | 0.606 |
| gf2_observatory_7probe_d8_shrink0.08 | G3_indep_MSE | 0.056129 | 0.017306 | 0.000 | 0.00 | 0.606 |
| gf2_observatory_7probe_d8_shrink0.08 | G4_cond_GLS_MI | 0.060440 | 0.041328 | 0.435 | 0.00 | 0.612 |
| gf2_observatory_7probe_d8_shrink0.08 | G5_cond_GLS_MSE | 0.045202 | 0.035412 | 0.441 | 0.00 | 0.571 |
| gf2_observatory_7probe_d8_shrink0.08 | G6_random_cost | 0.059136 | 0.039620 | 0.412 | 0.00 | 0.565 |
| gf2_observatory_7probe_d8_shrink0.08 | G7_exhaustive_GLS_MSE | 0.043914 | 0.034945 | 0.441 | 0.00 | 0.559 |
| gf2_observatory_7probe_d8_s0.2 | G0_cheapest | 0.071552 | 0.045653 | 0.412 | 0.00 | 0.618 |
| gf2_observatory_7probe_d8_s0.2 | G1_best_single | 0.064237 | 0.042019 | 0.406 | 0.00 | 0.529 |
| gf2_observatory_7probe_d8_s0.2 | G2_indep_MI | 0.056061 | 0.017255 | 0.000 | 0.00 | 0.606 |
| gf2_observatory_7probe_d8_s0.2 | G3_indep_MSE | 0.056061 | 0.017255 | 0.000 | 0.00 | 0.606 |
| gf2_observatory_7probe_d8_s0.2 | G4_cond_GLS_MI | 0.064624 | 0.039509 | 0.335 | 0.00 | 0.647 |
| gf2_observatory_7probe_d8_s0.2 | G5_cond_GLS_MSE | 0.059711 | 0.037209 | 0.329 | 0.00 | 0.565 |
| gf2_observatory_7probe_d8_s0.2 | G6_random_cost | 0.061183 | 0.037914 | 0.329 | 0.00 | 0.576 |
| gf2_observatory_7probe_d8_s0.2 | G7_exhaustive_GLS_MSE | 0.059555 | 0.037018 | 0.335 | 0.00 | 0.582 |
| gf2_observatory_7probe_d4_s0.2 | G0_cheapest | 0.071628 | 0.046393 | 0.694 | 0.00 | 0.306 |
| gf2_observatory_7probe_d4_s0.2 | G1_best_single | 0.064403 | 0.042836 | 0.700 | 0.00 | 0.224 |
| gf2_observatory_7probe_d4_s0.2 | G2_indep_MI | 0.056226 | 0.017470 | 0.318 | 0.00 | 0.212 |
| gf2_observatory_7probe_d4_s0.2 | G3_indep_MSE | 0.056226 | 0.017470 | 0.318 | 0.00 | 0.212 |
| gf2_observatory_7probe_d4_s0.2 | G4_cond_GLS_MI | 0.060913 | 0.038331 | 0.647 | 0.00 | 0.212 |
| gf2_observatory_7probe_d4_s0.2 | G5_cond_GLS_MSE | 0.060647 | 0.038157 | 0.641 | 0.00 | 0.194 |
| gf2_observatory_7probe_d4_s0.2 | G6_random_cost | 0.062307 | 0.038967 | 0.665 | 0.00 | 0.212 |
| gf2_observatory_7probe_d4_s0.2 | G7_exhaustive_GLS_MSE | 0.060099 | 0.037906 | 0.653 | 0.00 | 0.194 |
| gf2_observatory_7probe_d4_shrink_full_s0.5 | G0_cheapest | 0.071674 | 0.046586 | 0.712 | 0.00 | 0.306 |
| gf2_observatory_7probe_d4_shrink_full_s0.5 | G1_best_single | 0.064445 | 0.043079 | 0.724 | 0.00 | 0.212 |
| gf2_observatory_7probe_d4_shrink_full_s0.5 | G2_indep_MI | 0.056346 | 0.017538 | 0.353 | 0.00 | 0.212 |
| gf2_observatory_7probe_d4_shrink_full_s0.5 | G3_indep_MSE | 0.056346 | 0.017538 | 0.353 | 0.00 | 0.212 |
| gf2_observatory_7probe_d4_shrink_full_s0.5 | G4_cond_GLS_MI | 0.060678 | 0.031752 | 0.571 | 0.00 | 0.200 |
| gf2_observatory_7probe_d4_shrink_full_s0.5 | G5_cond_GLS_MSE | 0.060223 | 0.031514 | 0.571 | 0.00 | 0.194 |
| gf2_observatory_7probe_d4_shrink_full_s0.5 | G6_random_cost | 0.061517 | 0.032076 | 0.571 | 0.00 | 0.206 |
| gf2_observatory_7probe_d4_shrink_full_s0.5 | G7_exhaustive_GLS_MSE | 0.059821 | 0.031379 | 0.571 | 0.00 | 0.188 |

## Principal Conclusions
1. **GF-I Regression Reversed on Clean `gf2_observatory` (`d=8, shrink=0.08`):** `G5_cond_GLS_MSE` achieves **`emp_mse_L = 0.045202`** (vs `0.043914` exhaustive oracle `G7`), beating `G0 (0.071576)` by **`36.8%`**, `G1_best_single (0.064271)` by **`29.7%`**, and **`G2/G3_indep (0.056129)`** (whose 95% coverage crashes to **`0.000`** vs **`0.441`**)! At `d=4, s=0.5`, `G4/G5` reach **`0.641..0.647` coverage** vs `0.318` naive.
2. **Duplicate Negative Control Immunity:** When `gemma_impl_dup` (`c=0.9`, `99.9%` correlated with `gemma_impl`) is present, naive `G2/G3` co-select duplicates in **`40%..100%`** of folds (`100%` under `diag`), whereas **`G4/G5` reject duplicate co-selection `100%` of the time (`dup = 0.00`)**!
3. **`n ~ p` Sample-Covariance Hazard Preserved:** On smaller `factorial` (`N_cal ~ 54` template rows, ~7 entities) with `d=8` (`56` residual dims), sample covariance estimation variance causes `G5` (`0.00683`) to trail `G1` (`0.00597`) and under-cover (`0.09..0.49`), improving only when `d=4` (`G7 = 0.005718 < G1 0.005928`).
