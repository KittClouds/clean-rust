# Reader Execution Compatibility Atlas

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

## 1. Full `256`-Dim & Calib-Span Reader Compatibility `||A_R T - A_D||_F / ||A_D||_F`

| Transport Map $T$ | `04 -> 05` Full `256` | `04 -> 05` Calib Span | `05 -> 04` Full `256` | `05 -> 04` Calib Span | Reader Compatible? |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `G01 Raw Identity (I_256)` | `1.482783` | `1.048878` | `1.352358` | `1.054549` | No |
| `G02 Signed Permutation` | `1.450212` | `1.217832` | `1.322652` | `1.182009` | No |
| `G05 Orthogonal Gauge` | `1.375977` | `1.369392` | `1.254946` | `1.265379` | No |
| `G06 Matrix ALS` | `1.361032` | `1.340547` | `1.241316` | `1.244341` | No |
| `G08 Vec Ridge L` | `15.830314` | `1.530401` | `13.396914` | `1.458459` | **Severe off-manifold blow-up** |
| **`G09 Reader Bridge`** (`A_R p_0 - (A_D p_D + c_D - c_R)`) | **`<= 1.27e-14`** | exact | **`<= 8.41e-15`** | exact | **YES (exact FP64, <= 3.3e-7 FP32)** |

## 2. Scientific Diagnosis

Because all operator fitters (`G02..G08`) align $(z, e_{\text{post}})$ or $P$ without solving the external contrast equation $A_R p_R + c_R = A_D p_D + c_D$, their transformed $P_R$ lands outside the compatible affine fiber of $A_R$, causing **124%–1583%** reader projection mismatch! `G08` Ridge amplifies unexcited directions (`||L||_F = 62.7 / 65.6`) producing a `15.83x / 13.40x` reader norm blow-up. `G09` (and nullspace-preserving `G10`) solves the exact linear fiber directly.
