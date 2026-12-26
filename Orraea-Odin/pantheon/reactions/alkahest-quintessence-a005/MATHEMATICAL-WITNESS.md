# QUINTESSENCE-a005 · Mathematical Witness

1. For a cubic exterior form `T(u,v,w) = D_u D_v D_w f(0)` over GF(2), the rowspace of the contraction vectors `{r_{i,j}}` equals the minimal linear support `W = supp(T)`.
2. `dim(W) = 3` implies `T = b_0 wedge b_1 wedge b_2` uniquely over GF(2) (since `det(GL(3, F_2)) = {1}`). Expanding `b_0*b_1*b_2` mod `x^2 = x` recovers the exact quadratic & affine residual.
3. For `f = l * q`, `l` lies in the nullspace of the linear system `l wedge T = 0` over 4-subsets of active coordinates (`6/6` recovered for `k3 = 7`!).
4. **Counterexample to contraction-rank-only complexity prediction:** `f_A = x_0*(x_1 x_2 ^ x_3 x_4 ^ x_5 x_6)` has `k3 = 7` yet needs `3` ANDs, whereas `f_B = x_0 x_1 x_2 ^ x_3 x_4 x_5` has smaller `k3 = 6` yet needs `4` ANDs.
