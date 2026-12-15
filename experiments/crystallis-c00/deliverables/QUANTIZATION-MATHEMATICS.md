# CRYSTALLIS C00 · Quantization & Rotation Mathematics

## 1. Exact Block-Diagonal Randomized Hadamard Rotation (`R_256`)

For projection $y = Wx$ with input dimension $d_{\text{in}} \in \{768, 3072\}$ (both exact multiples of $B = 256$), we construct an orthogonal transform:
$$R = \text{diag}(R_0, R_1, \dots, R_{k-1}), \qquad R_j = \frac{1}{\sqrt{256}} H_{256} D_j$$
where $H_{256}$ is the symmetric unnormalized Walsh-Hadamard matrix and $D_j = \text{diag}(\pm 1)$ is generated deterministically from SplitMix64 seeded per block (`DEFAULT_ROTATION_SEED = 0x4352595354414c31`). Since $R^T R = I$:
$$y = (W R^T)(R x) = W_{\text{rot}} x_{\text{rot}}$$

- **Control Parity (`CR-H03` prerequisite):** Synthetic FP64 orthogonality & projection tests pass (`max_err < 1e-12`), AVX2 256-wide FWHT matches scalar FP64 to `< 1e-6`, and end-to-end unquantized `C2_ROT_UNQUANT` ($R^T(RW)$ across all 84 matrices on CPU) reproduces `C0_FP16_REF` with **`min_cosine = 1.00000` (`0.9999993` exact)** and **`ndcg@10 = 0.7154` (exact match)**.
- **Shared Rotated Buses (`4` per layer instead of `7`):** `q, k, v` share Bus 0 (`R_768`); `gate, up` share Bus 2 (`R_768`). Nonlinearities (`SiLU`, gating, `RMSNorm`, `RoPE`, softmax, residual add) execute strictly in unrotated basis.

## 2. Empirical Activation Anisotropy & Weight Outliers (`CR-H03`)

Over `64` disjoint calibration sequences (`8,142` tokens) captured in [ACTIVATION-COVARIANCE-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/ACTIVATION-COVARIANCE-ATLAS.json) and [WEIGHT-DISTRIBUTION-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/WEIGHT-DISTRIBUTION-ATLAS.json):

- **Layer 0 Bus 0 (`attn_in`):** `raw_diag_max / raw_diag_min` drops from **`193,880,882.35`** to **`6.37`** (`30,426,958×` anisotropy reduction).
- **Layer 0 Bus 1 (`o_proj` in):** `1,864.08` -> `11.65` (`160.0×`). Layer 1 Bus 1: `1,998.52` -> `13.63`. Layer 1 Bus 3 (`down_proj` in): `2,076.06` -> `5.12` (`405.6×`).
- **Sample Weight Tensor (`L0 q_proj`):** excess kurtosis drops from `7.392` (`max_abs = 0.5664`) to `5.823` (`max_abs = 0.3553`).

## 3. Codebook & Scale Optimization (`CR-H04`, `CR-H05`, `CR-H06`)

All candidate schemes were benchmarked identically across all `84` projection matrices (`113,246,208` weights) and reported in [WEIGHT-DISTRIBUTION-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/WEIGHT-DISTRIBUTION-ATLAS.json):

| Variant | Bits | Group $G$ | Rotation | Codebook | Scale Solver | Init Rel-MSE | Final F16 Rel-MSE |
|---|---:|---:|---|---|---|---:|---:|
| `unrot_unif_b4_g256` | 4 | 256 | No | Uniform | Alternating MSE | `0.01557` | `0.01326` |
| `unrot_lm_b4_g256` | 4 | 256 | No | Gauss Lloyd-Max | Alternating MSE | `0.01145` | `0.00977` |
| `rot_unif_b4_g256` | 4 | 256 | Yes | Uniform | Alternating MSE | `0.01385` | `0.01197` |
| `rot_gauss_direct_b4_g256` | 4 | 256 | Yes | Gauss Lloyd-Max | Direct RMS | `0.00940` | `0.00940` |
| `rot_gauss_opt_b4_g256` | 4 | 256 | Yes | Gauss Lloyd-Max | Alternating MSE | `0.00940` | **`0.00889`** |
| `rot_emp_opt_b4_g256` | 4 | 256 | Yes | Empirical Jina LM | Alternating MSE | `0.00940` | **`0.00888`** |
| `rot_actdiag_b4_g256` | 4 | 256 | Yes | Gauss Lloyd-Max | Activation Diag | `0.00940` | `0.00890` |
| `rot_actblk_b4_g256` | 4 | 256 | Yes | Gauss Lloyd-Max | 5%-Damped Block Cov | `0.00940` | `0.01259` |
| `rot_gauss_opt_b4_g128` | 4 | 128 | Yes | Gauss Lloyd-Max | Alternating MSE | `0.00931` | `0.00851` |
| `rot_gauss_opt_b4_g64` | 4 | 64 | Yes | Gauss Lloyd-Max | Alternating MSE | `0.00916` | **`0.00799`** |
| `rot_gauss_opt_b3_g256` | 3 | 256 | Yes | Gauss Lloyd-Max | Alternating MSE | `0.03422` | `0.03320` |
| `rot_gauss_opt_b2_g256` | 2 | 256 | Yes | Gauss Lloyd-Max | Alternating MSE | `0.11662` | `0.11576` |

Key mathematical findings:
1. **Gaussian Lloyd-Max matches Jina's Empirical Rotated Distribution (`CR-H04` nuance):** After `H_256` rotation, the empirical Jina Lloyd-Max centroids converge nearly identically to analytical $\mathcal{N}(0, 1)$ constants (e.g. 2-bit: `[-1.507, -0.453, +0.453, +1.507]` vs Gaussian `[-1.510, -0.453, +0.453, +1.510]`; 4-bit MSE `0.00888` vs `0.00889`), confirming Gaussian Lloyd-Max is near-Bayes-optimal after orthogonal mixing.
2. **Offline Alternating Scale Optimization (`CR-H05` confirmed):** Alternating $a^* = (c^T z)/(c^T c)$ and Voronoi reassignment converges with zero nonfinite values and `0` degenerate groups, cutting 4-bit MSE by `5.4%` (`0.00940 -> 0.00889`) at zero additional runtime bytes (`2 B` FP16 scale per 256 weights).
3. **Activation Block-Covariance Conditioning (`CR-H06`):** Undamped GPTQ-style `ActivationBlockCov` initially overfit nullspace eigenvectors of $\Sigma_{\text{rot}}$ (`weight_rel_mse` degraded to `0.01378`, `proj_diag_rel_mse` degraded). Adding **5% diagonal ridge shrinkage** ($\Sigma_{\text{damp}} = \Sigma_{\text{rot}} + 0.05\bar{\sigma} I$) and monotone loss gating keeps weight MSE slightly higher (`0.01259`) as expected when trading weight MSE for correlated activation cancellation, **but raises end-to-end query minimum cosine from `0.95609` (`C5`) / `0.95279` (`C6`) to `0.97017` (`C6B`)**.
4. **Uniform Layer/Projection Sensitivity (`CR-H07` surprise):** Per-[LAYER-SENSITIVITY-ATLAS.json](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/deliverables/LAYER-SENSITIVITY-ATLAS.json), `proj_diag_rel_mse` varies by `< 2%` across all layers (`0.00881` at L02/L11 to `0.00892` at L07) and projection types (`0.00878` `k_proj` to `0.00890` `down_proj`). No single layer or projection exhibits an extreme outlier cliff once rotated.
5. **QJL 1-Bit Residual (`CR-§14` rejected for static weights):** Although QJL produces unbiased linear inner-product estimators in randomized Hilbert spaces, inside a 12-layer fixed nonlinear transformer the stochastic $\pm \frac{\|r\|_2 \sqrt{\pi/2}}{d}$ sign noise accumulates across layers, degrading `min_cosine` from `0.95609` to `0.92492` while consuming `69.22 MiB`.
