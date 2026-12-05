# Reader Reachability and Norm Feasibility

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

## Theorem M4: Contrast Factorization, Exact Reachability & Nullspace Equivalence

Let $D = I_5 \otimes \begin{bmatrix}-1 & 1 & 0 \\ -1 & 0 & 1\end{bmatrix} \in \mathbb{R}^{10 \times 15}$ eliminate common ternary-group logit shifts gauge-invariantly. At `h_init = 0`:

$$r_s(p_s) = A_s p_s + c_s, \quad A_s = D W_{s,P} \in \mathbb{R}^{10 \times 256}, \quad c_s = D b_s \in \mathbb{R}^{10}.$$

Empirical SVD on both frozen seeds (`READER-CONTRAST-INTERFACE-CENSUS.json`):
- `K_M11_s20261204_u300`: $\text{rank}(A_{04}) = 10$, nullity $= 246$, $\kappa(A_{04}) = 3.6037$, $\|c_{04}\|_2 = 0.222286$.
- `K_M11_s20261205_u300`: $\text{rank}(A_{05}) = 10$, nullity $= 246$, $\kappa(A_{05}) = 3.5883$, $\|c_{05}\|_2 = 0.243170$.
- Cross-seed bias delta $\|c_{05} - c_{04}\|_2 = 0.3651$.

### Consequences

1. **Universal Linear Reachability:** Because $\text{rank}(A_R) = 10 = \dim(\text{codomain})$, $A_R A_R^+ = I_{10}$ identically ($\| (I - A_R A_R^+) v \|_2 \le 1.3\times 10^{-14}$ across all tested episodes). Every contrast vector $v = A_D p_D + c_D - c_R$ lies inside $\text{range}(A_R)$.
2. **Unique Minimum-Frobenius Preimage (`G09`):** Solving $A_R p_0 = v$ with minimal $\|p_0\|_2$ yields $p_0 = A_R^+ v = A_R^T (A_R A_R^T)^{-1} v$, verified by dual SVD and Cholesky/linear normal equations to `0.0` matrix diff and `<= 3.34e-7` probability diff.
3. **Hard Norm Boundary (`P_max = 4.0`):** Because $A_R$ and $c_R$ rescale contrast logits differently across seeds ($\|p_0\|_2$ can exceed $4.0$ when transferring from larger reader singular gain / shifted offset into `04`), norm feasibility $\|p_0\|_2 \le 4.0$ is the **sole bottleneck**: `0/89` (`100%` cov) on `04->05` `Pop_C_G_Novel`, vs `2/89` (`97.75%` cov, rejected norms `4.389233`, `4.061357`) on `05->04`.
4. **246-Dimensional Execution Equivalence (`G10`):** Adding any $n \in \ker(A_R)$ leaves $r_R(p_0 + n) = r_R(p_0)$ invariant (`max prob diff <= 2.98e-7`), allowing geometric alignment inside the null ball $R_N = \sqrt{4.0^2 - \|p_0\|_2^2}$.
