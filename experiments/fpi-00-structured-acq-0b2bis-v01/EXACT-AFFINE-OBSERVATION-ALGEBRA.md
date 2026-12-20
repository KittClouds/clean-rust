# FPI-00 Stage 0B.2B-I-S — Exact Affine Observation Algebra (`Gate 01`)

## 1. Finite-Field Affine Linear Model ($\mathrm{GF}(3)^4 \to \mathrm{GF}(3)$)

For $x = (x_0, x_1, x_2, x_3) \in \mathrm{GF}(3)^4$ with augmented feature vector $a(x) = [x_0, x_1, x_2, x_3, 1] \in \mathrm{GF}(3)^5$ and latent parameter vector $\omega = [w_0, w_1, w_2, w_3, b]^\top \in \mathrm{GF}(3)^5$:

$$f_\omega(x) \equiv a(x) \cdot \omega \pmod 3$$

- **Bijection verification:** Exhaustive evaluation over all $81 = 3^4$ inputs and $243 = 3^5$ parameter vectors (`19,683` evaluations) yields `243` distinct truth tables (`bijection_243_verified: true`).
- **Non-conflation of $\mathrm{GF}(2)$ vs $\mathrm{GF}(3)$:** Over $\mathrm{GF}(2)$, addition and subtraction coincide (`XOR`, $1 + 1 = 0 = 1 - 1$). Over $\mathrm{GF}(3)$, additive inverses satisfy $-y \equiv 2y \pmod 3$, and $(y - y_0) \bmod 3 \neq (y + y_0) \bmod 3$ on `6 / 9` ordered pairs $(y, y_0) \in \{0,1,2\}^2$.

## 2. Exact Inference Quantities (`Solver 1: GF(3) RREF` vs `Solver 2: Exhaustive Enumerator`)

Given support observations $S = \{(x_t, y_t)\}_{t=1}^m$, form augmented matrix $[A \mid y] \in \mathrm{GF}(3)^{m \times 6}$ where row $t$ is $[a(x_t) \mid y_t]$:

1. **Consistency:** System is consistent iff Gauss-Jordan RREF over $\mathrm{GF}(3)$ has no pivot in column $5$ ($0 = c \neq 0 \bmod 3$).
2. **Compatible Hypothesis Count (Uniform Full-Family Prior):** If consistent with rank $r = \mathrm{rank}_{\mathrm{GF}(3)}(A) \in \{0..5\}$, nullspace $\mathcal{N}(A)$ has dimension $5 - r$ and $|\Omega(S)| = 3^{5 - r}$ hypotheses $\omega \in \omega_p + \mathcal{N}(A)$.
3. **Query Identifiability:** Query $q$ has unique output iff $N \cdot a(q) \equiv 0 \pmod 3$ for every nullspace basis row $N \in \mathcal{N}(A)$ (equivalently, $a(q) \in \mathrm{rowspan}_{\mathrm{GF}(3)}(A)$).
4. **Posterior Output Distribution:** If identifiable, $p(y \mid q, S) = \mathbb{I}[y = (\omega_p \cdot a(q)) \bmod 3]$; if unidentifiable under uniform prior on $\mathrm{GF}(3)^5$, coset translations span $\{0,1,2\}$ equally so $|\{ \omega \in \Omega(S) : a(q)\cdot\omega = y\}| = 3^{4-r}$ for each $y \in \{0,1,2\}$ and $p(y \mid q, S) = 1/3$.

## 3. Dual-Implementation Executable Verification (`DEV_TRAIN_0B2B`)

Tested in [run_0b2bis_gate00_04.py](file:///c:/code%20land/clean-rust/experiments/fpi-00-structured-acq-0b2bis-v01/scripts/run_0b2bis_gate00_04.py) across all `135` authorized `DEV_TRAIN_0B2B` rules × all `10` feasible $(r, k)$ support cells (`1,350` episodes, `21,600` disjoint queries):

| Verification Metric | Result |
|---|---:|
| Bijection across full `243` family (`81` inputs) | `true` (`243 / 243`) |
| `executable_train_worlds_tested` | `1,350` |
| `executable_queries_tested` | `21,600` |
| `rank_disagreements` (`GF(3) RREF` vs requested cell rank) | **`0`** |
| `compat_count_disagreements` (`3^(5-r)` vs exhaustive enumerator) | **`0`** |
| `identifiability_disagreements` (nullspace perp vs enumerator unanimity) | **`0`** |
| `posterior_max_abs_diff` | **`0.0`** |
| Contradiction witness (`rule 81` corrupted observation) | Consistent: `false`, `n_compat: 0` (both) |
