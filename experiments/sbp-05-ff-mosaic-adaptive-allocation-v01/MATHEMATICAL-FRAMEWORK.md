# Mathematical Framework (`SBP-05`)

Verified in IEEE-754 `float64`:

1. **Candidate-Set Authority Union Bound (`Stage A`):**
   - For supersession write set $W(e)$ and query read set $R(q)$, mark $z[g(i)] \leftarrow 1$ for all $i \in W(e)$ and authorize unverified backing lookup only when $\forall r \in R(q),\; z[g(r)] = 0$.
   - Across any dependent sequence of $T$ operations where marginal candidate omission probability satisfies $P(\text{miss}_t) \le \alpha_t$:
     $$P\!\left(\bigcup_{t=1}^T \text{miss}_t\right) \le \sum_{t=1}^T \alpha_t.$$

2. **Authority Conversion Invariant (`Stage B`):**
   - Let $S$ be the true obsolete set and $D(z)$ the blocked set under authority representation $z$. Soundness is $S \subseteq D(z)$.
   - Without fresh evidence, a transition $z_{\text{old}} \to z_{\text{new}}$ is conservatively sound whenever:
     $$D(z_{\text{old}}) \subseteq D(z_{\text{new}}).$$
   - A marked group of size $m$ encodes $2^m - 1$ distinct nonempty invalidation states; expanding group bit storage to individual slots (`group -> exact`) cannot recover lost distinctions (must block all $m$ items unless retired).

3. **Switching-Cost Break-Even & Stateful Policy Regret (`Stage C`):**
   - Under per-operation benefit $g > 0$, migration cost $C$, and workload duration $H$: net benefit $= H g - C$, break-even $H^* = C / g$ (must include return-switch cost when workload oscillates!).
   - Stateful evolution $x_{t+1}^\pi = F(x_t^\pi, e_t, a_t^\pi)$, empirical policy regret against best fixed complete trajectory:
     $$R_T = L_T(\text{adaptive}) - \min_{\pi \in \mathcal{F}} L_T(\pi).$$

4. **Task-Weighted Rank-$r$ Anchor Compression (`Stage D`):**
   - For retained anchor $M$, protected directions $K_P$, and $\lambda > 0$, define $Q = K_P K_P^T + \lambda I \succ 0$.
   - Minimizing $\|(M - X) K_P\|_F^2 + \lambda \|M - X\|_F^2 = \|(M - X) Q^{1/2}\|_F^2$ over $\mathrm{rank}(X) \le r$ has exact optimum:
     $$X^* = [M Q^{1/2}]_r Q^{-1/2},$$
     where $[\cdot]_r$ is the rank-$r$ truncated SVD.
