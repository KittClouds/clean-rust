# TRANSIT · GREENFIELD I · Shared-Upstream Error Correlation & Conditional Innovations

## 1. Synthetic Shared-Trunk Saturation (`P3-01`)

| Child Count `K` | True GLS Fisher `J_true` | Naive Indep Fisher `J_naive` |
| --- | --- | --- |
| 1 | 1.3333 | 1.3333 |
| 4 | 1.7778 | 5.3333 |
| 16 | 1.9394 | 21.3333 |
| 32 | 1.9692 | 42.6667 |

- **20,000 Monte Carlo Trials (`K=16`, 95% `chi^2_2`):** True conditional GLS achieves **`0.95145`** empirical coverage vs naive independence **`0.24845`**.

## 2. Empirical Validation on Real Shared-Trunk Chains (`observatory`, `N_te = 24`)

Forked reverse chains `spec -> impl -> root` and `early -> impl -> root` sharing upstream `impl -> root` in `observatory`:

- **Measured top-8 residual error correlation (shared trunk):** **`0.9991`** (range `0.9976..0.9999` per mode!).
- **Cross-encoder residual correlation (`spec->impl->root` vs `Jina root -> Gemma root`):** **`0.9655`** (dominated by shared fixed unseen-entity residual!).
- **Fisher trace (Naive vs GLS):** `11036.5` (overconfident) -> **`6360.2`**.
- **Real 95% `chi^2_8` Calibration:** Naive independent = **`0.5833`** (`14/24`), vs **Joint GLS = `1.0000` (`24/24`)**, while reducing RMS 8D error (`0.12564` -> **`0.11986`**).
