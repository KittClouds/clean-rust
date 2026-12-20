# Authority Risk & Coverage Report (`SBP-05 Stage A`)

Verifies cumulative miss probability across dependent `T`-step streams against the union bound $\sum_{t=1}^T \alpha_t$.

- **Union Bound Satisfaction Check (`all cells`):** `True`
- Even when step-level candidate miss probability matches $\alpha_t \approx 0.05$, at `T=100` to `T=500` cumulative exposure grows linearly unless bitvector width `b` scales or uncorroborated items abstain (`A06`).
- Conditional stale return risk approaches zero only when candidate sets cover BOTH write and read noise balls — which directly limits `GroupOR` usable lifetime before saturation forces mode migration or authority expansion (`Stage B / C`).
