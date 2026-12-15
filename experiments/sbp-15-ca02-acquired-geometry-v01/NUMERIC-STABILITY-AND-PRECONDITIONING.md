# Numerical Stability and Preconditioning (Stage A)

- **A7 SVD vs Normal Equations (`kappa(A) = 1.0e+07`, `kappa(A^T A) = 1.0e+14`):**
  - Stable SVD `relF = 5.982e-10` vs Normal equations `relF = 1.499e-03`.
- **Whitening Invariance (Unregularized vs Ridge):**
  - Exact unregularized left-preconditioned fit mapped back agrees with direct SVD (`diff = 1.772e-10`).
  - Canonical Ridge penalty `||B||_F^2` vs whitened penalty `||B_w||_F^2` differs significantly (`diff = 1.019618`), confirming preconditioning cannot be treated as invariant under regularization.
