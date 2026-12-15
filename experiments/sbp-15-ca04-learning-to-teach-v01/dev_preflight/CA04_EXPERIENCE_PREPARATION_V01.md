# CA-4 Phase P3 · Learned Experience Preparation (`sbp-15-ca04-learning-to-teach-v01`)

- **Episodes (`kappa in {10, 30}`, 4D):** `36`
- **Exact Equation Equivalence `||Q_hat (Q_hat^T theta) - theta||`:** `2.02e-15`
- **Batch Solver Error Across Both Frames:** `5.52e-31`

## 1. Frame Preparation Means (Sequential 4-Update Budget)

| Frame Strategy | Mean Sequential MSE |
|---|---:|
| Canonical Fixed `I_4` | 1.441359 |
| Generic 4x4 Hadamard `H_4` | 1.556170 |
| Sham Rotation `Q_sham` | 1.094313 |
| Recipient-Specific Acquired `Q_hat` (`sigma=0.05` expanded cal) | 0.045269 |

- **Paired Reduction (`Q_hat` vs Canonical):** `+1.3961` (`96.86%`), 95% CI `[+0.7016, +2.2348]`
- **Paired Reduction (`Q_hat` vs Generic Hadamard):** `+1.5109` (`97.09%`)

## 2. Canonical Response Equivalence vs Mixed-Action Boundary & Deferral

- `||G_canon(diag(1,1,1,1)) - G_canon(diag(1,3,10,30))||`: `0.00e+00` (exact canonical indistinguishability)
- Canonical-only artifact queried on `canonical_and_mixed`: deferred = `True`
- Expanded mixed-action calibration recovered `diag(1,3,10,30)` scales: `[1.0, 3.0, 10.0, 30.0]` (L2 err `0.00e+00`)
