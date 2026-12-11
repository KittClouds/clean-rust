# CONSTELLATION · CROSS-FACTOR CORRESPONDENCE & OBSERVABILITY (`C10`)

Analyzed between centered 768D `gemma300_q4` semantic directions and 6D independent AST structural coordinates on `H0-SCALE` (`5,040` spans, `469` docs):
- **Top-5 Cross-Covariance SVD (`C_HS`):** `[0.17735, 0.06838, 0.02441, 0.01898, 0.00897]`
- **Top-5 Regularized CCA Correlations:** `[0.6816, 0.4174, 0.3606, 0.2473, 0.2101]`
- **Matched Null Top-5 CCA (permuted across docs):** `[0.0712, 0.053, 0.0444, 0.0401, 0.0346]`
- **Held-out Doc-Disjoint Predictability (`sem -> struct R^2`):** **`0.3519`**
- **Observability Residual Fraction of Gold Direction in Independent Structure:** `0.1544`

Even with real shared-document correlation (`CCA = 0.682` vs null `0.071`), **`~64.8%` of structural variance is not linearly predictable from semantic embeddings**, establishing genuine informational complementarity rather than mere redundancy.
