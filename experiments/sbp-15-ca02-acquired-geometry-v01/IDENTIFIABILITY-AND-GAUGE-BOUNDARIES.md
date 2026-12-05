# Identifiability and Gauge Boundaries (Stage A)

- **A3 Well-Conditioned Wrong Orthogonal Bridge:** `kappa(H) = 1.000000`, composite residual `0.00e+00`, yet standalone `relF(B_hat, B) = 1.41421356` (`sqrt(2)`).
- **A4 Scalar Attenuation Bias (`a=1, h=1.1, b=2`):** `b_hat = 1.8181818182` for `n in {1, 8, 128}`; noiseless additional samples do NOT remove bridge scale error.
- **A5 Continuous `GL(d, R)` Gauge (`d=4`):** Transforming `M0 -> G M0`, `M1 -> M1 G^-1` leaves composite output unchanged (`diff = 4.23e-16`) while changing `M0` by `relF = 1.299390` until independent anchor recovery (`res = 1.92e-16`).
- **A6 Exact Singular Rank Deficiency (`A = diag(1,0)`):** Composite outputs match identically (`diff = 0.00e+00`) for `B=I` vs `B'=diag(1,2)` (`full relF = 0.707107`), proving identifiability holds ONLY on `im(A)`.
