# OPEN QUESTIONS · `SBP-02`

1. **Directional / Projected Regularization:** Instead of isotropic $(K K^T + \lambda I)^{-1} k_j$ (which tilts $u_\lambda$ toward correlated neighbor $k_1$ in `CE-04`), does a rank-reduced nullspace-biased regularizer weighting protected directions separately achieve better high-$\rho$ noisy trade-offs?
2. **Adaptive Cache-to-Dense Ratio Allocation (`H06` Follow-up):** Can an adaptive sparse-dense allocator dynamically shift byte ratio from `dense` ($M$) to `sparse` slots as total budget crosses the capacity threshold ($K \cdot 160 \text{ B}$), avoiding `hybrid`'s `0.7908` cap at `4096 B`?
3. **Closed-Loop Noisy Coordinate Estimation & Re-Anchoring (`World D` 100-step drift):** How frequently must compressed dense representations re-anchor or shed accumulated estimation random walk ($\mathcal{O}(\sqrt{T}\sigma)$) without external oracle resets?
4. **Composition & Organ Ordering (`H05`, Reserved Expedition 02/03):** How do local selective change organs compose sequentially (`Admit -> Address -> Revise -> Propagate` vs reversed/parallel orderings) under matched information contracts?
