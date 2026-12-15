# FPI-00 Stage 0B.2B-I-G — Coefficient Representation Transport (`Gate 07`)

Evaluated on `Cohort_G1_79` (`79` admitted episodes / `1,264` queries, split `TRAIN = 61` / `TUNE = 18`).

## 1. Transformed Recovery & Inverse Original-Space Transport (`K_M11` & Controls)

| Frozen Specimen | Stratum | `per_coeff_u` `[w'0..w'3, b']` | Mean `u` Acc | Joint `omega_u` == Joint `omega_x` Transp | `hard_x` Transp Acc | Soft `G1` Acc | `243`-Pushforward vs Native `u` (`Naive x Marg Div`) |
|---|---|---|---:|---:|---:|---:|---|
| **`K_M11_s20261204`** | `All 79` | `[0.506, 0.443, 0.468, 0.494, 0.987]` | `0.5797` | **`0.3797`** | **`0.5759`** | `0.5752` | **`1.986e-7`** (`0.5856`) |
| `K_M11_s20261204` | `TRAIN 61` | `[0.525, 0.443, 0.459, 0.525, 0.984]` | `0.5869` | `0.3770` | `0.5686` | `0.5666` | — |
| `K_M11_s20261204` | **`TUNE 18`** | `[0.444, 0.444, 0.500, 0.389, 1.000]` | `0.5556` | **`0.3889`** | **`0.6007`** | **`0.6042`** | — |
| **`K_M11_s20261205`** | `All 79` | `[0.456, 0.456, 0.481, 0.519, 0.937]` | `0.5696` | **`0.3418`** | **`0.5641`** | `0.5696` | **`1.936e-7`** (`0.6352`) |
| `K_M11_s20261205` | `TRAIN 61` | `[0.459, 0.459, 0.443, 0.525, 0.934]` | `0.5639` | `0.3279` | `0.5543` | `0.5645` | — |
| `K_M11_s20261205` | **`TUNE 18`** | `[0.444, 0.444, 0.611, 0.500, 0.944]` | `0.5889` | **`0.3889`** | **`0.5972`** | **`0.5868`** | — |
| `K_M10_s20261204` | `All 79` | `[0.354, 0.443, 0.367, 0.342, 0.253]` | `0.3519` | `0.0759` | `0.3734` | `0.3797` | — |
| `K_M01_s20261204` | `All 79` | `[0.494, 0.443, 0.443, 0.557, 0.962]` | `0.5797` | `0.0380` | `0.3386` | `0.4122` | — |

## 2. Joint Probability Transport Boundary

- **Exact 243-rule bijection pushforward:** Enumerating $p_u(\omega') = \prod_{j=0}^4 p_j(\omega'_j)$ across all `243` rules and pushing every rule weight back via $(w = B^{-\top}w', b = b' - w^\top t) \bmod 3$ agrees with native transformed `conv3` predictions to float32 machine precision (`1.986e-7` / `1.936e-7`).
- **Marginal product failure in original `x`-space:** Multiplying the resulting marginal distributions of $(w_0..w_3, b)$ in original coordinates diverges from true query probabilities by up to **`0.5856` / `0.6352` probability units**, proving why joint distribution transport (not marginal coordinate-by-coordinate factorization) is mathematically required whenever $B^{-\top}$ is non-diagonal.
- **No unseen-vs-TRAIN novelty bias in `K_M11`:** Joint coefficient transport in the held-out `TUNE -> TUNE` (`18`) stratum (**`38.89%`** in BOTH seeds) is at least as high as in `TUNE -> TRAIN` (`61`, `37.70%` / `32.79%`).
