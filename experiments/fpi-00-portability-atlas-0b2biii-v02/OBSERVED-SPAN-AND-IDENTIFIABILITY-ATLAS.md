# Observed Span and Identifiability Atlas

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`  
**Source JSON:** [`OPERAND-AND-ERROR-TARGET-GEOMETRY.json`](file:///c:/code%20land/clean-rust/experiments/fpi-00-portability-atlas-0b2biii-v02/OPERAND-AND-ERROR-TARGET-GEOMETRY.json)

## 1. Singular Spectra & Conditioning of `Z` and `E_post`

| Signal | Seed | Matrix Rank | Effective Rank | Condition Number $\kappa$ | Cross-Seed Linear CKA |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Z` (5,032 x 16) | `20261204` | `16 / 16` | `8.77` | `71.4` | `0.5201` |
| `Z` (5,032 x 16) | `20261205` | `16 / 16` | `8.94` | `79.0` | `0.5201` |
| `E_post` (5,032 x 16) | `20261204` | `16 / 16` | `3.82` | `65,660.9` | `0.7960` |
| `E_post` (5,032 x 16) | `20261205` | `16 / 16` | `3.75` | `20,398.5` | `0.7960` |

## 2. Identifiability Localization

1. **Input space `Z` is well-conditioned ($\kappa \approx 71–79$, `eff_rank ~ 8.8–8.9`),** allowing `G07_NonorthGL` on `Z` only moderately ill conditioning ($\kappa = 2,209–3,163$ when inverted without `O(16)`).
2. **Error target space `E_post` is heavily anisotropic (`eff_rank ~ 3.75–3.82`, $\kappa = 20,399–65,661$):** While formally full rank `16`, almost all plastic write energy concentrates in ~4 output directions, while the remaining ~12 tiny-variance directions have singular values near $10^{-3}$–$10^{-4}$.
3. **Why `G07 Nonorthogonal GL` Explodes (`cond_out = 3.47M / 6.42M`):** Trying to solve an unorthogonalized invertible change of basis $G_{\text{out}}$ across an ill-conditioned 3.8-eff-rank `E_post` manifold amplifies noise in the weakly excited complement by millions-fold (`> cond_cap = 100.0`), making nonorthogonal GL numerically unsafe even if formal rank equals `16`.
4. **Why `G08 Vectorized Ridge` ($\text{eff\_rank}(L) \approx 26.4–27.0$) Cannot Recover Off-Manifold Coordinates:** Even with `66,048` affine parameters over `256` dimensions, regularization truncates to `~27` effective directions out of `256` and still misses `15.83 / 13.40` full-space reader compatibility.
