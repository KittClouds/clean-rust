# CHRYSOPOEIA-a002 · First-Class Negative & Boundary Results

1. **Frozen Dispatch Heuristic Underperformed (`6/18` vs Oracle):** Straight-line `2r`-popcnt symplectic loops outperformed `ctz`-based packed row-mask loops even at full rank `r = 32` (`n = 64`: `2.724 ms` vs `3.486 ms`). The pre-frozen threshold was therefore too conservative.
2. **Sparse Low-Rank Edge (`n=16, sparse_2p`):** Scalar direct ANF (`0.327 ms`) narrowly beat symplectic factored (`0.351 ms`, `2` monomials vs `2` factored pairs).
3. **Admitted Grammar Boundary:** Exact coefficient-equivalence certificates remain strictly conditional on the quadratic grammar; arbitrary higher-degree black-box functions require a separate scientific decision.
