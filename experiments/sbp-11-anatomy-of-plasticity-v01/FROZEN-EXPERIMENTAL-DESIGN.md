# FROZEN EXPERIMENTAL DESIGN — `sbp-11-anatomy-of-plasticity-v01`

- **Frozen UTC:** `2026-12-02T12:35:56Z` | **Evaluation Exposure:** **`UNEXPOSED_PRE_EVAL`**
- **Supplement:** `note_e5db9a58b00b4a2f@1` (`90d2b8ef2eeba6440a672be4e3efdac29a1de4fdec39fb8d1ab8bd581befb7eb`)
- **Machine Config Receipt:** `FROZEN-CONFIG.json` (`2478` bytes, SHA-256 `c4e23e0635f60ae85e0c6175f153ce031aa21731f60ed3f4abfa8cc8243f0365`)
- **Resource Caps:** Persistent `<= 16384 B`, Peak `<= 32768 B` (Foundation `384 B` + actual `float64` / table allocations).

## Selected DEV Configurations (`DEV_SEEDS = [1101, 1202, 1303] x 8 = 24 eps/cell`)
- **Linear Regression:** `{"normalized_lms": "eta=1.00", "ordinary_sgd": "eta=0.100", "rls_ridge": "alpha=0.01", "signed_fast_weights": "lam=1.00,eta=0.25"}`
- **Binary GF(2) Parity (`d=6, K=16`):** `{"normalized_lms": "eta=1.0", "ordinary_sgd": "eta=0.1", "rls_ridge": "alpha=0.01", "signed_fast_weights": "lambda=0.5,eta=0.25"}`
- **Stage D Correlation Secondary Beta:** `{"best_corr_dev": "lam=0.00,beta=0.25", "primary_factorial_beta": "1.00 (locked by Supplement Section 3.6)"}`

## Complete DEV Grid Summary
| Task | Algorithm | Config | DEV Loss | Persist B | Peak B | Updates | Feasible |
|---|---|---|---:|---:|---:|---:|---|
| `linear_regression_dev` | `normalized_lms` | `eta=0.10` | `0.635267` | `640` | `800` | `16.0` | `True` |
| `linear_regression_dev` | `normalized_lms` | `eta=0.25` | `0.356538` | `640` | `800` | `16.0` | `True` |
| `linear_regression_dev` | `normalized_lms` | `eta=0.50` | `0.171601` | `640` | `800` | `16.0` | `True` |
| `linear_regression_dev` | `normalized_lms` | `eta=1.00` | `0.111403` | `640` | `800` | `16.0` | `True` |
| `linear_regression_dev` | `rls_ridge` | `alpha=0.01` | `0.000003` | `1216` | `1392` | `16.0` | `True` |
| `linear_regression_dev` | `rls_ridge` | `alpha=0.10` | `0.000271` | `1216` | `1392` | `16.0` | `True` |
| `linear_regression_dev` | `rls_ridge` | `alpha=1.00` | `0.015393` | `1216` | `1392` | `16.0` | `True` |
| `linear_regression_dev` | `rls_ridge` | `alpha=10.00` | `0.224151` | `1216` | `1392` | `16.0` | `True` |
| `linear_regression_dev` | `signed_fast_weights` | `lam=0.50,eta=0.25` | `0.861319` | `640` | `800` | `16.0` | `True` |
| `linear_regression_dev` | `signed_fast_weights` | `lam=0.50,eta=1.00` | `0.687973` | `640` | `800` | `16.0` | `True` |
| `linear_regression_dev` | `signed_fast_weights` | `lam=0.90,eta=0.25` | `0.536770` | `640` | `800` | `16.0` | `True` |
| `linear_regression_dev` | `signed_fast_weights` | `lam=0.90,eta=1.00` | `0.505419` | `640` | `800` | `16.0` | `True` |
| `linear_regression_dev` | `signed_fast_weights` | `lam=1.00,eta=0.25` | `0.303620` | `640` | `800` | `16.0` | `True` |
| `linear_regression_dev` | `signed_fast_weights` | `lam=1.00,eta=1.00` | `3.125087` | `640` | `800` | `16.0` | `True` |
| `linear_regression_dev` | `ordinary_sgd` | `eta=0.005` | `0.817073` | `640` | `800` | `16.0` | `True` |
| `linear_regression_dev` | `ordinary_sgd` | `eta=0.020` | `0.509734` | `640` | `800` | `16.0` | `True` |
| `linear_regression_dev` | `ordinary_sgd` | `eta=0.050` | `0.257630` | `640` | `800` | `16.0` | `True` |
| `linear_regression_dev` | `ordinary_sgd` | `eta=0.100` | `0.178393` | `640` | `800` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `normalized_lms` | `eta=0.1` | `0.514421` | `624` | `768` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `normalized_lms` | `eta=0.25` | `0.513291` | `624` | `768` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `normalized_lms` | `eta=0.5` | `0.514521` | `624` | `768` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `normalized_lms` | `eta=1.0` | `0.507163` | `624` | `768` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `rls_ridge` | `alpha=0.01` | `0.510896` | `976` | `1120` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `rls_ridge` | `alpha=0.1` | `0.513651` | `976` | `1120` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `rls_ridge` | `alpha=1.0` | `0.517972` | `976` | `1120` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `rls_ridge` | `alpha=10.0` | `0.518508` | `976` | `1120` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `signed_fast_weights` | `lambda=0.5,eta=0.25` | `0.507434` | `624` | `768` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `signed_fast_weights` | `lambda=0.5,eta=1.0` | `0.507434` | `624` | `768` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `signed_fast_weights` | `lambda=0.9,eta=0.25` | `0.511889` | `624` | `768` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `signed_fast_weights` | `lambda=0.9,eta=1.0` | `0.511889` | `624` | `768` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `signed_fast_weights` | `lambda=1.0,eta=0.25` | `0.514594` | `624` | `768` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `signed_fast_weights` | `lambda=1.0,eta=1.0` | `0.514594` | `624` | `768` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `ordinary_sgd` | `eta=0.005` | `0.516195` | `624` | `768` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `ordinary_sgd` | `eta=0.02` | `0.513515` | `624` | `768` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `ordinary_sgd` | `eta=0.05` | `0.511552` | `624` | `768` | `16.0` | `True` |
| `binary_gf2_parity_dev` | `ordinary_sgd` | `eta=0.1` | `0.511018` | `624` | `768` | `16.0` | `True` |
| `stage_d_corr_dev` | `corr_S` | `lam=0.00,beta=0.25` | `0.000000` | `704` | `784` | `16.0` | `True` |
| `stage_d_corr_dev` | `corr_S` | `lam=0.00,beta=0.50` | `0.000000` | `704` | `784` | `16.0` | `True` |
| `stage_d_corr_dev` | `corr_S` | `lam=0.00,beta=1.00` | `0.000000` | `704` | `784` | `16.0` | `True` |
| `stage_d_corr_dev` | `corr_S` | `lam=0.50,beta=0.25` | `0.000000` | `704` | `784` | `16.0` | `True` |
| `stage_d_corr_dev` | `corr_S` | `lam=0.50,beta=0.50` | `0.000000` | `704` | `784` | `16.0` | `True` |
| `stage_d_corr_dev` | `corr_S` | `lam=0.50,beta=1.00` | `0.000000` | `704` | `784` | `16.0` | `True` |
| `stage_d_corr_dev` | `corr_S` | `lam=0.90,beta=0.25` | `0.000000` | `704` | `784` | `16.0` | `True` |
| `stage_d_corr_dev` | `corr_S` | `lam=0.90,beta=0.50` | `0.000000` | `704` | `784` | `16.0` | `True` |
| `stage_d_corr_dev` | `corr_S` | `lam=0.90,beta=1.00` | `0.000000` | `704` | `784` | `16.0` | `True` |
| `stage_d_corr_dev` | `corr_S` | `lam=1.00,beta=0.25` | `0.500000` | `704` | `784` | `16.0` | `True` |
| `stage_d_corr_dev` | `corr_S` | `lam=1.00,beta=0.50` | `0.500000` | `704` | `784` | `16.0` | `True` |
| `stage_d_corr_dev` | `corr_S` | `lam=1.00,beta=1.00` | `0.500000` | `704` | `784` | `16.0` | `True` |
