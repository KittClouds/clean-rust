# CONSTELLATION · ADDITIVE VS INTERACTIVE COOPERATION & LOCAL COUPLING (`C11`, `C12`)

## 1. Additive `S_0` vs Quadratic `S_1` Under Held-Out Evaluation
- **Natural `H0-SCALE` (3-fold doc-disjoint):** Additive `B4_calibrated_additive_S0` reached **`nDCG@10 = 0.6416` (`R@10 = 0.7569`)** whereas held-out quadratic `B6_quadratic_interaction_S1` **dropped** to `nDCG@10 = 0.6189` (`R@10 = 0.7292`). Interaction overfit developmental pairs when additive scoring already sufficed.
- **`GF2` Additive-Sufficient Task (`E3`):** `B4` and `B6` tied identically (`R@10 = 1.0000`, `nDCG@10 = 0.6771`).
- **Genuine Sign-Agreement Interaction Tasks:** On `CP-07` (`XOR`), linear additive scoring failed (`gamma = -1.0`) while bilinear `S(a, b) = a b` solved cleanly (`+2.0`). On `GF2` cross-template polarity (`root -> impl`, matching `±1` template polarity), additive `B4` scored `R@10 = 0.0000` while `B6` lifted held-out `R@10` to **`0.1875`** (`nDCG@10 = 0.0557`).

## 2. Bounded Local SPD Coupling Conditioning (`BoundedFactorCoupling`)
| `||K||_2` | Measured `lambda_min(G')` | Measured `lambda_max(G')` | Bound `[1 - ||K||_2, 1 + ||K||_2]` | Condition Number |
|---:|---:|---:|---|---:|
| 0.00 | 1.000000 | 1.000000 | [1.00, 1.00] | 1.00x |
| 0.20 | 0.800000 | 1.200000 | [0.80, 1.20] | 1.50x |
| 0.40 | 0.600000 | 1.400000 | [0.60, 1.40] | 2.33x |
| 0.80 | 0.200000 | 1.800000 | [0.20, 1.80] | 9.00x |
| 0.99 | 0.010000 | 1.990000 | [0.01, 1.99] | 199.00x |
