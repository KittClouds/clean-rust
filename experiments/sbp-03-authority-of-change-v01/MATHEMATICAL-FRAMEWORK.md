# Mathematical Framework (`SBP-03`)

All exact checks run in IEEE-754 `float64`.

## 1. Evidence Likelihood-Odds Chain Rule (`Stage B`)
For binary proposition $Y \in \{0, 1\}$ and sequence $E_1, \dots, E_n$:
$$\log \frac{P(Y=1 \mid E_1 \dots E_n)}{P(Y=0 \mid E_1 \dots E_n)} = \log \frac{P(Y=1)}{P(Y=0)} + \sum_{i=1}^n \log \frac{P(E_i \mid Y=1, E_{<i})}{P(E_i \mid Y=0, E_{<i})}.$$
- **Conditional Independence Special Case:** Factorizes only when $P(E_i \mid Y, E_{<i}) = P(E_i \mid Y)$.
- **Deterministic Copy Zero-Increment Theorem:** If $E_i = g(E_k)$ with $k < i$ is a deterministic copy whose copying channel is independent of $Y$ given $E_k$, then $P(E_i \mid Y, E_{<i}) = P(E_i \mid \neg Y, E_{<i}) = \mathbf{1}[E_i = g(E_k)]$, contributing exactly $0$ incremental log-odds.
- **Observationally Equivalent Twin Histories:** Equal public posteriors under equal priors force deterministic binary Bayes error $(1 - \mathrm{TV}(P_0, P_1))/2 = 0.50$. Conditional risk at zero commitment coverage ($0/0$) is mathematically undefined (`None` / `NaN`, never `0.0`).

## 2. Computational Arbitration Chain Rule (`Stage C`)
Let $I$ = correct target identity, $V$ = valid operational authority, $F$ = feasible execution under geometry/resource bounds, given public history $H$:
$$P(I, V, F \mid H) = P(I \mid H)\, P(V \mid I, H)\, P(F \mid I, V, H).$$
Notice $I, V, F$ are **not** assumed independent (`V` may depend on the identified candidate `I`; `F` depends on `(I, V)` and estimated coordinates).

## 3. Binary Commit Bayes Threshold (`Stage C`)
Given correct-commit utility $+B > 0$, wrong-commit cost $-C < 0$, and defer utility $0$:
- Expected commit utility $= p B - (1 - p) C \ge 0 \iff p \ge \frac{C}{B + C}$.
- With explicit defer cost $d > 0$ or finite evidence query cost $q > 0$, thresholds shift cleanly: commit vs defer switches at $p B - (1-p)C \ge -d \iff p \ge \frac{C - d}{B + C}$; querying extra evidence is optimal only when $\mathbb{E}[\max(0, U(H')) - \max(0, U(H))] > q$.

## 4. Scoped Supersession Information Lower Bound (`Stage D`)
Consider $N$ independent keys whose current version `v2` was validly committed and subsequently evicted from fast tier, leaving an older backing tier holding values from `v1` (while `v2` payloads are absent and no extra oracle channel exists). Across all $2^N$ independent patterns specifying whether each slot was superseded (`v2` committed & lost vs `v1` still current), distinguishing `CURRENT_V1` from `UNKNOWN_SUPERSEDED` with zero stale-current errors without resorting to blanket abstention requires retaining at least $1$ bit per slot ($N$ bits across $\ge 2^N$ distinct internal authority states, pigeonhole principle).
