# Mathematical Framework (`SBP-04`)

All analytical verifications run in IEEE-754 `float64`.

## 1. Bounded-Supersession Information Lower Bound (`B1`)
For a known fixed universe of $N$ independently supersedable keys where at most $s \le N$ items have been superseded:
$$\text{StateCount}(N, s) = \sum_{i=0}^{s} \binom{N}{i}, \qquad \mathrm{Bits}_{\min}(N, s) = \left\lceil \log_2 \sum_{i=0}^{s} \binom{N}{i} \right\rceil.$$
When $s = N$, $\sum \binom{N}{i} = 2^N$ giving $N$ bits. This is an information-theoretic encoding lower bound under zero side information, not a self-indexing runtime cost.

## 2. Conservative Grouped Invalidation (`B2`)
Partition $N$ fixed known keys into $b$ equal groups of size $m = N / b$. Each group maintains 1 monotone OR invalidation bit (`mark = 1` upon observing any authorized supersession in the group; never cleared before backing retirement).
Under i.i.d. Bernoulli($p$) item supersession:
- **Grouped Conditional Valid-Old Recovery:** An old backing item in group $g$ remains unblocked iff all $m-1$ groupmates were untouched:
  $$C_{\text{group}}(p) = (1 - p)^{m-1}.$$
- **Fixed Individual Tracking (`b` slots of `N` keys):** $C_{\text{indiv}} = b / N$.
- **Exact Analytical Crossover ($m > 1$):**
  $$C_{\text{group}}(p^*) = \frac{b}{N} \iff p^* = 1 - \left(\frac{b}{N}\right)^{\frac{1}{m-1}}.$$
  Example: $N=8, b=2, m=4 \implies p^* = 1 - 0.25^{1/3} = 0.370039475...$; at $p = 0.05$, $(0.95)^3 = 0.857375$ vs $0.25$; at $p = 0.50$, $(0.50)^3 = 0.125 < 0.25$.
Grouped OR invalidation yields `0` false negatives (zero stale resurrection) ONLY under valid identity binding, complete insertion of supersessions, and no premature bit reset.

## 3. Monotone Bloom Invalidation Summary (`B3`)
For $b$-bit monotone array with $k$ independent hashes and $n$ distinct inserted version/key tokens (never cleared before safe epoch retirement):
$$P_{\text{FP}} \approx \left(1 - e^{-k n / b}\right)^k.$$
Collision raises false positives (suppressing a valid old value into `UNKNOWN`), while zero bits are unset -> zero false negatives as long as all supersessions are inserted faithfully and identity resolution holds (`note_e43a0581a1a44093`). Note also hashing overhead (`keys`, `epoch`, `seed` metadata) counts toward full persistent bytes.
