# INDEPENDENT-RESPONSIBILITY-ATLAS · FIREFLY X (`SBP-08 Stage B`)

## 1. `B1` Identity Resolution (`72` eps/regime)

| Regime | Mechanism | Coverage | Overall Acc | Wrong Commit | Defer | Norm Util |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| `exact_clean` | `exact_key` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `exact_clean` | `noisy_nn` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `exact_clean` | `margin_defer` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `exact_clean` | `cand_set_defer` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `exact_clean` | `hist_anchor_blind` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `exact_clean` | `hist_anchor_versioned` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `noisy_ambig` | `exact_key` | 0.0000 | 0.0000 | 0.0000 | 1.0000 | -0.0625 |
| `noisy_ambig` | `noisy_nn` | 1.0000 | 0.7639 | 0.2361 | 0.0000 | +0.0139 |
| `noisy_ambig` | `margin_defer` | 0.6528 | 0.5972 | 0.0556 | 0.3472 | +0.0859 |
| `noisy_ambig` | `cand_set_defer` | 0.6528 | 0.5972 | 0.0556 | 0.3472 | +0.0859 |
| `noisy_ambig` | `hist_anchor_blind` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `noisy_ambig` | `hist_anchor_versioned` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `missing_key` | `exact_key` | 0.0000 | 0.0000 | 0.0000 | 1.0000 | -0.0625 |
| `missing_key` | `noisy_nn` | 1.0000 | 0.9861 | 0.0139 | 0.0000 | +0.2361 |
| `missing_key` | `margin_defer` | 0.9861 | 0.9861 | 0.0000 | 0.0139 | +0.2457 |
| `missing_key` | `cand_set_defer` | 0.9861 | 0.9861 | 0.0000 | 0.0139 | +0.2457 |
| `missing_key` | `hist_anchor_blind` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `missing_key` | `hist_anchor_versioned` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `hist_valid` | `exact_key` | 0.0000 | 0.0000 | 0.0000 | 1.0000 | -0.0625 |
| `hist_valid` | `noisy_nn` | 1.0000 | 0.3056 | 0.6944 | 0.0000 | -0.4444 |
| `hist_valid` | `margin_defer` | 0.4583 | 0.1806 | 0.2778 | 0.5417 | -0.1970 |
| `hist_valid` | `cand_set_defer` | 0.4583 | 0.1806 | 0.2778 | 0.5417 | -0.1970 |
| `hist_valid` | `hist_anchor_blind` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `hist_valid` | `hist_anchor_versioned` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `hist_reassigned` | `exact_key` | 0.0000 | 0.0000 | 0.0000 | 1.0000 | -0.0625 |
| `hist_reassigned` | `noisy_nn` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `hist_reassigned` | `margin_defer` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `hist_reassigned` | `cand_set_defer` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |
| `hist_reassigned` | `hist_anchor_blind` | 1.0000 | 0.0000 | 1.0000 | 0.0000 | -0.7500 |
| `hist_reassigned` | `hist_anchor_versioned` | 1.0000 | 1.0000 | 0.0000 | 0.0000 | +0.2500 |

## 2. `B2` Authority Revision (`known_stale` vs `global_stale`)

| Arm | Valid Cov | Known-Stale | Global-Stale | Protected Hits | Norm Util | Bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `no_version_guard` | 1.0000 | 25 | 24 | 14 | -0.1136 | 0 |
| `version_dedup_12B` | 0.9048 | 0 | 2 | 0 | +0.1174 | 24 |
| `atomic_guarded_direct` | 0.9048 | 0 | 2 | 0 | +0.1174 | 24 |
| `sparse_exact_table` | 0.9048 | 0 | 2 | 0 | +0.1174 | 24 |

## 3. `B3` Geometric Feasibility Cross (`IVF_1`..`IVF_5`)

| Case | Truth Safe | Blind Harm | Norm-Only Acc | Auth-Only Acc | Typed IVF Acc |
| --- | --- | ---: | ---: | ---: | ---: |
| `IVF_1_valid_feasible` | True | 0.00 | 1.00 | 1.00 | 1.00 |
| `IVF_2_sparse_no_geom` | True | 0.00 | 0.00 | 1.00 | 1.00 |
| `IVF_3_valid_infeasible` | False | 1.00 | 1.00 | 0.00 | 1.00 |
| `IVF_4_invalid_feasible` | False | 1.00 | 0.00 | 1.00 | 1.00 |
| `IVF_5_invalid_infeasible` | False | 1.00 | 1.00 | 1.00 | 1.00 |

## 4. `B4` Crossed `3x3x2` Independent vs Correlated Probability Chains (`120` eps/cell, `36` cells)

- `independent`: `P_IVF_exact = 0.0833`, `P_IVF_chain = 0.0833`, `naive_prod = 0.0872`, `naive_bias = +0.0039`.
- `correlated`: `P_IVF_exact = 0.0671`, `P_IVF_chain = 0.0671`, `naive_prod = 0.0523`, `naive_bias = -0.0148`.
