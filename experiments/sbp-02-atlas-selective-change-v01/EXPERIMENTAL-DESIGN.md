# FROZEN EXPERIMENTAL DESIGN · `SBP-02` (`Section 6.3` & `Section 12`)

Preregistered prior to executing `World A–D` runs:
1. **Numerical Tolerance:** Unit-scaled `float64` well-conditioned exact dual (`G04_clean`) must satisfy solver residual $\|K^T u - e_j\| \le 10^{-10}$, `E_target <= 1e-10`, and `L_max <= 1e-10`.
2. **Paired Event Streams & Independent Seeds:**
   - **Worlds A & B (Deterministic Geometric References):** Explicit analytic parity sweeps (`rho` in `{0, 0.25, 0.50, 0.75, 0.90, 0.96, 0.99, 1.00}` + `{-0.5, -0.9}`; `d` in `{8, 16, 32, 64}`, `K/d` in `{0.25, 0.50, 1.00, 2.00}`) plus deterministic geometric configurations (`orthogonal`, `clustered`, `correlated`, `low_rank`, `in_span`, `tiny_residual`).
   - **Worlds C & D (Fresh Paired Stochastic Runs):** Freeze `3` independent family-disjoint seeds **`[101, 202, 303]`**, `N_episodes = 24` per seed (`72` independent worlds per condition), relative perturbation noise convention $\hat{k} = \frac{k + \sigma \cdot z}{\|k + \sigma \cdot z\|}$ where $z \sim \mathcal{N}(0, \frac{1}{d} I)$ so expected perturbation norm $\| \sigma z \|_2 \approx \sigma$ independent of dimension $d$.
3. **Practical Superiority / Noninferiority Margins:**
   - **Regularized vs Exact Noisy (`H01.3`, `G05` vs `G04_noisy`):** `G05` practically improves trade-off iff `L_mean(G05) <= 0.7 * L_mean(G04_noisy)` under `sigma >= 0.03` and moderate collision ($\rho \ge 0.75$ or `K/d >= 0.5`), reporting `E_target` trade-off separately.
   - **Dense vs Sparse Crossover (`H06`, `World D` Matched Budgets `{1024, 2048, 4096, 8192}` bytes):** Crossover claimed ONLY when dense/hybrid beats fixed-byte LRU sparse by $\ge +0.05$ retention at matched total footprint AND sparse beats dense by $\ge +0.05$ once capacity suffices!
4. **Exclusion & Separation Rule:** `G03` (clean `exact_key`) and `G04_clean` (World C diagnostic with latent keys) remain labeled `STRONGER_INFO_COMPARATOR` and excluded from ordinary imperfect-coordinate claims.
