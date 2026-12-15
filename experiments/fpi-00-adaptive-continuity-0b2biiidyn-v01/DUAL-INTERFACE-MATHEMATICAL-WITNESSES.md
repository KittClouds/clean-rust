# Dual-Interface Mathematical Witnesses (`Gate 04`)

All mathematical invariants governing the dual-interface constrained objective
`min_{||n|| <= rho} ||B n - d||_2^2 + gamma ||n - n_g||_2^2` (`p = p_0 + U_R n`)
were verified directly against explicit constructions in `FP64` (see [CONSTRAINED-COMPILATION-VERIFICATION.json](file:///c:/code land/clean-rust/experiments/fpi-00-adaptive-continuity-0b2biiidyn-v01/CONSTRAINED-COMPILATION-VERIFICATION.json)).

## 1. Verified Identities

1. **Row-Major Kronecker Flattening:**
   For `p = vec_row(P)` (`R^{256}`) and operand `z` (`R^{16}`), `(I_{16} kron z^T) p == P z` (`max_abs_err = 0.0` in both directions) and `(M_W kron z^T) p == M_W P z` (`max_abs_err <= 8.88e-16`).
2. **Exact Isometric `192 -> 16` Factoring of `W_{R,P}`:**
   Factoring `W_{R,P} = U_W diag(S_W) V_W^T` with `M_W = diag(S_W) V_W^T` in `R^{16 x 16}` guarantees `||W_{R,P} x||_2 == ||M_W x||_2` identically. Explicitly stacking `192 x 256` blocks (`m=24`) produced singular spectra matching the compact `16 x 256` `M_W` stacking to `7.99e-15` (`04 -> 05`) and `1.24e-14` (`05 -> 04`).
3. **Full Nullspace Operator Rank & Conditioning:**
   Using `M = 584` rank-4 `ALIGN_FIT` `TRAIN` operands:
   - `20261204 -> 20261205`: `rank(B_raw) = 246`, `rank(B_core) = 246`; top 5 & min singular values of `B_core`: `[88.9078, 63.5266, 53.7584, 43.7326, 33.9588, ..., 0.2196]`.
   - `20261205 -> 20261204`: `rank(B_raw) = 246`, `rank(B_core) = 246`; top 5 & min singular values of `B_core`: `[86.1640, 84.7613, 52.7676, 40.6428, 33.6732, ..., 0.2300]`.
4. **SVD Secular KKT Bisection vs Independent Normal Equations (`np.linalg.solve`):**
   Across all 4 evaluation strata (`Pop_K` and `Pop_G`, both directions), the `dyn_core.solve_dual_trust_region_svd` solution matched an independent Cholesky/LU `np.linalg.solve` secular solver to `0.0` FP32 parameter diff, `<= 3.15e-12` KKT gradient norm, and `<= 3.26e-13` complementarity error (`mu * (||n|| - rho)`).
