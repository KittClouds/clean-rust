# MATHEMATICAL FRAMEWORK · `SBP-02 · Geometry of Local Change`

## 1. Exact Selective Update Law (`Section 7.1`)

For linear distributed binding memory $M = \sum_{i=1}^K v_i k_i^T \in \mathbb{R}^{d_v \times d}$ with fixed linear readout $\hat{v}_i = M k_i$, seek a rank-one update $\Delta M = \Delta v \, u^T$ modifying target $j$ by $\Delta v \neq 0$ while preserving every protected address $i \neq j$:
$$u^T k_j = 1, \qquad u^T k_i = 0 \; (\forall i \neq j) \iff K^T u = e_j.$$
Let $P_{-j}$ orthogonally project onto $\operatorname{span}\{k_i : i \neq j\}$ and define the target residual:
$$r_j = (I - P_{-j}) k_j.$$
- **Feasibility Condition:** An exact solution exists iff $r_j \neq 0$ (target $k_j \notin \operatorname{span}\{k_i : i \neq j\}$).
- **Minimum-Norm Solution:** $u^* = \frac{r_j}{\|r_j\|_2^2}$, with update effort:
  $$\|u^*\|_2 = \frac{1}{\|r_j\|_2}.$$
- **Two Unit Keys with Cosine $\rho$:** $\|r_j\|_2 = \sqrt{1 - \rho^2} \implies \|u^*\|_2 = \frac{1}{\sqrt{1 - \rho^2}}$ (e.g., at $\rho = 0.96$, $\|u^*\|_2 = 1 / \sqrt{1 - 0.9216} = 3.57142857\dots$). At $|\rho| = 1.0$, $\|r_j\|_2 = 0$ and exact selective isolation is impossible under fixed linear readout.
- **Noisy Address Estimation Bound:** If true keys $k_i$ are estimated with error $\epsilon_i = \hat{k}_i - k_i$, exact dual inversion on $\hat{K}$ leaks $|(u^*)^T \epsilon_i| \le \|u^*\|_2 \|\epsilon_i\|_2$: amplifying estimation error proportionally to $1/\|r_j\|_2$!

## 2. Regularized Selective Update (`Section 7.2`)

Trading target fidelity and protected leakage against update norm $\|u\|_2$:
$$u_\lambda = \arg\min_u \|K^T u - e_j\|_2^2 + \lambda \|u\|_2^2 = (K K^T + \lambda I)^{-1} k_j.$$
Notice:
- Target increment bias is $1 - u_\lambda^T k_j \ge 0$ (for $\lambda > 0$, undershoots requested $\Delta v$!).
- For replacement $v_j^{\text{new}}$ (as opposed to increment $\Delta v$), a solver MUST account for current readout: $\Delta v = v_j^{\text{new}} - M k_j$ (or $\Delta v = v_j^{\text{new}} - M \hat{k}_j$ under imperfect coordinates).
