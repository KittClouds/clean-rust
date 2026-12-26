# MERCURIUS-a003 · Mathematical Witness

For a quadratic Boolean function `f(x) = c0 ^ <l, x> ^ sum_{i<j: B[i,j]=1} x_i x_j`:
1. Every single quadratic coefficient toggle `(u, v)` adds the rank-2 alternating form `e_u e_v^T + e_v e_u^T` to `B`.
2. Therefore `|rank(B_new) - rank(B_old)| in {0, 2}` and `rank(B)` is always even.
3. Appending `(e_u, e_v)` preserves `f(x)` identically in `O(1)`; duplicate pairs annihilate in `O(1)` (`1,530` cancellations observed across `1,000,000` mutations).
4. Crystallization reduces `B` to exactly `r = rank(B)/2` symplectic pairs `(p_t, q_t)` with mandatory affine residual correction `l_res = l ^ XOR_t (p_t & q_t)`.
