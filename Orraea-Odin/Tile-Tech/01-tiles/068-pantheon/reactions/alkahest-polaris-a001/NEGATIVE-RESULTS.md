# POLARIS-a001 · First-Class Negative & Boundary Results

1. **Non-Catalytic Small-Dimension Regime (`n=8, k=4`):** At `n=8`, POLARIS projection + latent evaluation (`42` ops) is *more expensive* than direct ambient quadratic ANF evaluation (`34` ops). Break-even `N* = None` — algebraic catalysis does NOT pay at small ambient dimension.
2. **Single-Address Exception Slip (`F09_single_addr_exc`):** At `n=8`, 24 random verification probes missed the unique address `z` (`NONQUAD_BAD_CERT=1`), issuing a conditional quadratic-grammar certificate for `f_1(x) = 1_{x=z}`. This empirically confirms the impossibility of unconditional exactness under incomplete black-box probing.
3. **Local Python Implementations:** All `PolarisKernels` routines are local Python implementations referencing `noesis/`, `arithmetica-a004/`, and `prismatic/` contracts only (no native Odin functions linked in this Python crucible).
