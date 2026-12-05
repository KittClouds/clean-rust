# Local Update Commutator Atlas

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

## 1. Empirical Measurement at Plastic Support Step $t = 3$

We measure whether transporting $P_t^{(D)}$ across seeds via `G05` ($G_{\text{out}}, G_{\text{in}}$) commutes with one step of the frozen plastic update law $\Delta P$:

$$\mathcal{C}_t = \left(G_{\text{out}} P_t^{(D)} G_{\text{in}}^T + \Delta P_t^{(R)}(z_t^{(R)}, e_t^{(R)})\right) - G_{\text{out}} \left(P_t^{(D)} + \Delta P_t^{(D)}(z_t^{(D)}, e_t^{(D)})\right) G_{\text{in}}^T.$$

| Metric | `20261204 -> 20261205` | `20261205 -> 20261204` |
| :--- | :--- | :--- |
| Idealized orthogonal algebraic commutator | `0.000000` | `0.000000` |
| **Actual empirical $t=3$ commutator mean $\|\mathcal{C}_3\|_F$** | **`0.538850`** | **`0.537110`** |

## 2. Interpretation

Although an exact orthogonal transformation mathematically commutes with outer-product rank-1 updates **if** $z_R = G_{\text{in}} z_D$ and $e_R = G_{\text{out}} e_D$ pointwise (Theorem M2), actual cross-seed latents diverge (`Z` CKA `0.5201`, `Z` sample Gram diff `0.7138`), generating a substantial **`~0.54` Frobenius commutator discrepancy at every plastic step**. This localizes why static `O(16)` alignment cannot support seamless step-by-step plastic continuation without re-adaptation.
