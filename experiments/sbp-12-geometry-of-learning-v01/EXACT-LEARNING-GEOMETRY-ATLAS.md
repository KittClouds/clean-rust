# EXACT LEARNING GEOMETRY ATLAS (`Stage A`)

- **Exact Tolerance (`float64`):** `<= 1e-10` across all 7 independent witness suites.
- **Overall Stage A Gate (`Gate A`):** `True`.

## A1 · One-Sample Normalization vs Historical Orthogonality
- Orthogonal `(e1 -> 0, e2 -> 1)`, NLMS `eta=1, eps=0`: residuals `[0.0, 0.0]`.
- Non-orthogonal `(e1 -> 0, (e1+e2)/sqrt(2) -> 1)`, NLMS `eta=1, eps=0`: residual on `x1` becomes `-0.707106781187` (exact `-1/sqrt(2)`, error `1.11e-16`), proving NLMS undoes prior non-orthogonal fits.
- Exact 2-sample projection / pseudoinverse: max residual `2.22e-16`.

## A3 · Coordinate-Transform Invariance (`R^d` Orthogonal & `GF(2)` Invertible)
- **Real `R^d` (`Q` Haar):** RLS prediction difference `<= 8.88e-16` (exact invariant); Diagonal Ridge diff `1.400362` and AdaGrad diff `1.765758` are coordinate-dependent.
- **Binary `GF(2)` (`x' = A x`, `w' = A^{-T} w`):** Canonical elimination is exact invariant across `d in {2, 4, 6}`, whereas coordinate mistake-flip fails invariance (`1`+ divergences per dimension).

## A4 · Exact RLS vs Stacked QR vs Batch Ridge
- `alpha=0.01`: RLS-vs-Batch `3.98e-14`, RLS-vs-QR `3.98e-14`, Rotated-vs-Base `3.38e-14`.
- `alpha=0.1`: RLS-vs-Batch `5.61e-15`, RLS-vs-QR `5.33e-15`, Rotated-vs-Base `2.11e-15`.
- `alpha=1.0`: RLS-vs-Batch `3.33e-16`, RLS-vs-QR `8.33e-16`, Rotated-vs-Base `7.08e-16`.
