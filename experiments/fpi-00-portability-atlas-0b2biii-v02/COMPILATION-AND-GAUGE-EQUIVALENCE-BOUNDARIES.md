# Compilation and Gauge Equivalence Boundaries

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

## 1. Exact Mathematical Boundary Between Gauge Equivalence and Compilation

- **Gauge Equivalence (`GL(16) x GL(16)` or `O(16) x O(16)`):** Preserves the bilinear map $z \mapsto P z$ everywhere in $\mathbb{R}^{16}$ and is invertible on $\mathbb{R}^{16\times 16}$. Requires paired internal dynamics $(z_t^{(D)}, e_t^{(D)})$ and $(z_t^{(R)}, e_t^{(R)})$ to satisfy exact linear conjugation ($X_D X_D^T \propto X_R X_R^T$ for $O(16)$). **Refuted empirically across independently trained seeds (`20261204` vs `20261205`)** by `0.7138 / 0.6988` sample Gram divergence and `~49%` action error.
- **Reader Compilation (`G09`, affine preimage on `range(A_R)`):** Requires ONLY that $\text{range}(A_D) \subseteq \text{range}(A_R) + (c_R - c_D)$ (here $\text{rank}(A_R) = 10$ gives 100% linear reachability) and norm admissibility $\|A_R^+ v\|_2 \le 4.0$. It **quotients out the 246-dim nullspace** and cannot claim to preserve the complete computational organ (`H0 execution != organ equivalence`).
- **Hybrid Bridge (`G10`):** Bridges the gap at H0 by installing $p_0 \oplus \alpha \Pi_{\ker(A_R)} T_{G05} p_D$, restoring `90.7%–93.1%` of nullspace alignment without altering immediate reader logits (`<= 2.98e-7`). Whether this preserves future learnability (`III-H1`) stays explicitly open.
