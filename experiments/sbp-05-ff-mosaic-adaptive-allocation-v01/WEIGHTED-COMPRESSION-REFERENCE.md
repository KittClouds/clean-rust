# Weighted Compression Mathematical Reference (`SBP-05 Stage D / M4R`)

Exact optimum verified in IEEE-754 `float64`: $X^* = [M Q^{1/2}]_r Q^{-1/2}$, $Q = K_P K_P^T + \lambda I$.
- Weighted rank-4 objective: `1.58331059` vs. Unweighted SVD: `2.52263805`.
- Minimum objective over 25 local rank-4 perturbations: `2.14777287` (`no_perturbation_beats_star = True`).
- Low-rank `K_P` (`rank=2 <= r=4`, `lam=1e-6`) residual norm: `0.00000000`.
