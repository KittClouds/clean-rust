# Stage R2 · 4-World Corruption Attribution (`W0..W3 + NM`) & Bounded Intervention Authority (`EI0..EI6`)

- **Calibrated `EI5` Authority (`CAL_TUNE = 69`, `24` grid configs):** `b_g = 0.95`, `clip_b = 1.45`, `tau_disagree_stop = 0.48`, `tau_ig_ceil = 0.75`, `single_group_damp = 0.82`
- **Mathematical Invariants Passed (`all_passed=true`):** 10x Dup Diff = `0.000000` (`0` flips vs `EI0` `0.34230` / `7` flips), NaN Rejected = `857`, `2kb` Violations = `0`, `b_g` Monotonicity Max Violation = `0.000000`, Operational Twins Iso Max Diff = `0.000000`

## Clean-vs-Corrupt Authority Pareto (`CAL_TUNE = 69`, `RI01..RI15` x `[0%, 10%, 25%, 35%]`)

| Authority Arm | Clean F1% | Clean `D_ev` | Clean `U_ev` | `W1` Mean `E_prop` | `W1` Max `E_prop` | `W2` Rec pp | `W3` vs NM pp | Stop Corrupt % |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `EI0_UNCONSTRAINED` | 24.590 | 2 | +7 | +2.87 | +48 | +0.215 | +0.087 | 0.00 |
| `EI1_EXACT_DEDUP` | 24.658 | 2 | +9 | +2.74 | +48 | +0.262 | +0.113 | 0.85 |
| `EI2_BOUNDED_CAP` | 24.795 | 2 | +13 | +3.38 | +48 | +0.404 | +0.161 | 0.85 |
| `EI3_MULTI_VIEW_DISAGREE` | 24.650 | 2 | +8 | +2.33 | +40 | +0.260 | +0.079 | 0.86 |
| `EI4_LOO_STABILITY` | 24.513 | 2 | +4 | -0.05 | +4 | +0.142 | +0.095 | 5.40 |
| `EI5_FULL_AUTHORITY` | 24.650 | 2 | +8 | +0.03 | +4 | +0.284 | +0.115 | 5.41 |
