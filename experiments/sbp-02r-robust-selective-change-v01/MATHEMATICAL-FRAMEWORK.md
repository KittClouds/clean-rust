# Mathematical Framework (`SBP-02R`)

All proofs and numerical checks run in IEEE-754 `float64` with exact tolerance checks (`1e-10` unit scale unless condition-scaled).

## 1. Sherman-Morrison Equivalence for Target-Normalized Ridge (`B1`)
Let $Q = \hat{K}_- \hat{K}_-^T + \beta I \succ 0$ ($\beta > 0$), $\hat{K} = [\hat{k}_j, \hat{K}_-]$, $A = \hat{K}\hat{K}^T + \beta I = Q + \hat{k}_j \hat{k}_j^T$.
By Sherman-Morrison:
$$A^{-1}\hat{k}_j = \left(Q^{-1} - \frac{Q^{-1}\hat{k}_j\hat{k}_j^T Q^{-1}}{1 + \hat{k}_j^T Q^{-1}\hat{k}_j}\right)\hat{k}_j = \frac{Q^{-1}\hat{k}_j}{1 + \hat{k}_j^T Q^{-1}\hat{k}_j}.$$
Thus ordinary ridge $u_\beta = A^{-1}\hat{k}_j$ is **strictly collinear** with the target-constrained minimizer $u_c = \arg\min_{u^T \hat{k}_j = 1} u^T Q u = \frac{Q^{-1}\hat{k}_j}{\hat{k}_j^T Q^{-1}\hat{k}_j}$, specifically:
$$u_c = \frac{u_\beta}{\hat{k}_j^T u_\beta}.$$
Therefore `R03_normalized_ridge` introduces no new direction relative to `R02_ordinary_ridge`; target normalization only rescales step size (`1 / gain_j`), which lowers target error while amplifying $\|u\|$ and protected leakage proportionally.

## 2. Relaxed Necessary Norm Bound (`B2`)
Decompose $k_j = \hat{K}_- c + r_j$ with $r_j \perp \mathrm{span}(\hat{K}_-)$. Given $|k_j^T u| \ge 1 - \tau$ (or $k_j^T u \ge 1 - \tau$) and $|k_i^T u| \le \ell_i$ for $i \ne j$:
$$1 - \tau \le |c^T \hat{K}_-^T u + r_j^T u| \le \sum_{i \ne j} |c_i|\ell_i + \|r_j\|\,\|u\|.$$
Hence when $\|r_j\| > 0$:
$$\|u\| \ge \frac{\max\left(0,\; 1 - \tau - \sum_{i \ne j} |c_i|\ell_i\right)}{\|r_j\|}.$$
When $r_j = 0$, feasibility requires $1 - \tau \le \sum_{i \ne j} |c_i|\ell_i$. This bound is **necessary, not sufficient** (exact $K^T u$ signs and multi-constraint intersection can raise minimum feasible $\|u\|$ above the lower bound or render the system infeasible).

## 3. Convex Euclidean Uncertainty-Ball Feasibility & Minimization (`B3`)
For unknown true keys $k_i \in B_2(\hat{k}_i, \eta_i)$ ($\|k_i - \hat{k}_i\|_2 \le \eta_i$):
$$\sup_{k_i \in B_2(\hat{k}_i, \eta_i)} |u^T k_i - b_i| = |u^T \hat{k}_i - b_i| + \eta_i \|u\|_2,$$
with target $b_j = 1$, tolerance $\tau$, protected $b_i = 0$, leak bound $\ell_i$, and effort cap $\|u\|_2 \le U_{\max}$.
Because $\pm(u^T \hat{k}_i - b_i) + \eta_i t \le \text{tol}_i$ is linear in $(u, t)$ and $\|u\|_2 \le t$ is a single Lorentz cone, exact Phase I minimax feasibility and Phase II objective minimization form a convex Second-Order Cone Program (SOCP), solved in `float64` via primal-dual Newton log-barrier with exact feasibility/infeasibility certificates.

## 4. Cumulative Trajectory Drift Covariance Decomposition (`C1`)
For a fixed protected key $k_i$ and true readout drift $D_{i,T} = \sum_{t=1}^T \epsilon_{i,t}$:
$$\mathbb{E}\left[\|D_{i,T}\|_2^2\right] = \sum_{t=1}^T \mathbb{E}\left[\|\epsilon_{i,t}\|_2^2\right] + 2\sum_{1 \le s < t \le T} \mathbb{E}\left[\langle \epsilon_{i,s}, \epsilon_{i,t}\rangle\right].$$
$\sqrt{T}$ scaling holds ONLY when increments are zero-mean and uncorrelated across steps (`2 * cross_sum ≈ 0`); systematic bias or closed-loop state feedback yields super-diffusive ($T$) or bounded/reanchored regimes.
