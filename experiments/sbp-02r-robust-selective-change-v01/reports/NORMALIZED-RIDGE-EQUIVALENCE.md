# Normalized Ridge Equivalence (`B1`)

Verified Sherman-Morrison theorem `u_c = Q^-1 khat_j / (khat_j^T Q^-1 khat_j) = u_beta / (khat_j^T u_beta)` across `d in {8,16,24}, m in {2,6,12}, beta in {1e-4..2.0}`:
- Maximum entrywise discrepancy across full grid: **`3.385e-12`** (`< 1e-10` hard gate passed: `True`).
- Two-key analytic parity (`rho=0.96, lambda=0.10`):
  - Closed-form `E_target = 0.3814147` vs numeric `0.3814147`
  - Ordinary ridge `L = 0.332871` vs normalized ridge `L = 0.5381166` (`x1.6166`).
**Ruling:** `R03_normalized_ridge` introduces zero directional innovation relative to `R02_ordinary_ridge` and acts strictly as a scalar gain calibration baseline.
