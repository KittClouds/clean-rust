# INFORMATION ACCESS MATRIX · `SBP-02`

Strict separation between mathematical reference diagnostics, structured exact-key comparators, and ordinary imperfect-coordinate mechanisms (`Section 9`, `Section 6.3`).

| Mechanism ID | Mechanism Family | Hidden World ID / Label | Clean Latent Keys $k_i$ | Clean Exact Public Key `exact_key` | Noisy Public $(\hat{k}_t, \text{ts}, \text{src})$ | Classification |
|---|---|---|---|---|---|---|
| `G00` | No Update (control) | NO | NO | NO | YES | Ordinary Baseline Control |
| `G01` | Naïve Additive Write | NO | NO | NO | YES | Ordinary Unregulated |
| `G02` | Ordinary Delta Update ($M \leftarrow M + (v^{\text{new}} - M \hat{k}_j)\hat{k}_j^T$) | NO | NO | NO | YES | Ordinary Local Baseline |
| `G03` | Exact Structured-Key Sparse Storage | NO | NO | YES (strictly structured comparator) | YES | Stronger-Information Reference (`G03` separated) |
| `G04_clean` | Exact Dual / Residual Update (clean $K$) | NO | YES (Worlds A/B clean contract or Diagnostic) | NO | YES | Mathematical Reference / Clean-Key Diagnostic |
| `G04_noisy` | Exact Dual / Residual Update (estimated $\hat{K}$) | NO | NO | NO | YES (memory-stored noisy $\hat{K}$) | Ordinary Unregularized Inversion |
| `G05` | Regularized Dual Update $( \hat{K}\hat{K}^T + \lambda I )^{-1}\hat{k}_j$ | NO | NO | NO | YES (memory-stored noisy $\hat{K}$) | Ordinary Regularized |
| `G06` | Bounded Local Delta (norm-clipped + freshness) | NO | NO | NO | YES | Ordinary Bounded Local |
| `G07` | Sparse Collision-Residual Mechanism | NO | NO | NO | YES | Ordinary Sparse/Residual Isolate |
| `G08` | Noisy-Address Sparse Storage (margin defer + eviction) | NO | NO | NO | YES | Ordinary Matched-Info Sparse |
| `G09` | Lightweight Hybrid (Sparse Cache + Regularized Dense Residual) | NO | NO | NO | YES | Exploratory Hybrid (NOT full FF-Mosaic) |
