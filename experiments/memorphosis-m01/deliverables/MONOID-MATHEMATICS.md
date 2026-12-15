# MONOID MATHEMATICS · AttentionState<D>

## 1. The Exact Algebraic Structure
For any partition interval $I \subseteq [0, t_{\text{end}})$, query $q \in \mathbb{R}^D$, keys $k_t \in \mathbb{R}^D$, and values $v_t \in \mathbb{R}^D$, define the monoid element:
$$s(I) = (m_I, l_I, u_I) \in \mathbb{R}_{\cup\{-\infty\}} \times \mathbb{R}_{\ge 0} \times \mathbb{R}^D$$
where:
- **Empty identity** $e = (-\infty, 0, \mathbf{0})$ (represented cleanly whenever masked count $= 0$ or $l_I \le 0$),
- **Max logit** $m_I = \max_{t \in I} (q \cdot k_t / \sqrt{D})$,
- **Scaled sum-exp** $l_I = \sum_{t \in I} \exp(q \cdot k_t / \sqrt{D} - m_I)$,
- **Unnormalized weighted value** $u_I = \sum_{t \in I} \exp(q \cdot k_t / \sqrt{D} - m_I) v_t$.

## 2. Associative Binary Operator $\oplus$
Given disjoint subsets $A, B$ with elements $(m_A, l_A, u_A)$ and $(m_B, l_B, u_B)$:
- If $l_A \le 0$: return $(m_B, l_B, u_B)$.
- If $l_B \le 0$: return $(m_A, l_A, u_A)$. (Crucial guard: avoids $\text{Inf} - \text{Inf} = \text{NaN}$ in trailing buckets!)
- Otherwise let $m^* = \max(m_A, m_B)$, $\alpha = \exp(m_A - m^*)$, $\beta = \exp(m_B - m^*)$:
$$(m^*,\; \alpha l_A + \beta l_B,\; \alpha u_A + \beta u_B).$$

## 3. GQA & Causal Epilogue Invariance
Because $(K_t, V_t)$ at head $h_{\text{kv}}$ is mathematically identical across all $G=6$ grouped query heads $\{q_{6h_{\text{kv}}+g}\}_{g=0}^5$, loading a shared KV tile into SM shared memory yields bit-identical inputs per group while reducing unique KV DRAM reads by $G=6\times$. Final gated output multiplies $(u_{\text{total}} / l_{\text{total}}) \odot \sigma(\text{gate})$.
