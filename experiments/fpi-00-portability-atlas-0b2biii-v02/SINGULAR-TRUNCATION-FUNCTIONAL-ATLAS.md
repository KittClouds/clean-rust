# Singular Truncation Functional Atlas

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

Evaluates rank-$k$ SVD approximations $P^{(k)} = \sum_{i=1}^k \sigma_i u_i v_i^T$ ($k \in \{1, 2, 4, 8, 16\}$) on `Pop_C_G_Novel_89` against native rank-16 execution (`action_rel_rms_err` measured on support trace $z$):

## `20261204` (`Pop_C_G_Novel_89`)

| Rank $k$ | Acc | CLL | TV vs Full $k=16$ | Action Rel-RMS Error |
| :--- | :--- | :--- | :--- | :--- |
| `1` | `0.400983` | `1.062111` | `0.215925` | `0.358201` |
| **`2`** | **`0.607444`** | **`0.772003`** | **`0.015403`** | `0.140307` |
| **`4`** | **`0.606742`** | **`0.761443`** | **`0.000347`** | **`0.005530`** |
| `8` | `0.606742` | `0.761595` | `0.000000` | `0.000000` |
| `16` | `0.606742` | `0.761595` | `0.000000` | `0.000000` |

## `20261205` (`Pop_C_G_Novel_89`)

| Rank $k$ | Acc | CLL | TV vs Full $k=16$ | Action Rel-RMS Error |
| :--- | :--- | :--- | :--- | :--- |
| `1` | `0.384831` | `1.025899` | `0.155193` | `0.310036` |
| **`2`** | **`0.540028`** | **`0.838667`** | **`0.008054`** | `0.105158` |
| **`4`** | **`0.542135`** | **`0.834706`** | **`0.000323`** | **`0.004837`** |
| `8` | `0.542837` | `0.834821` | `0.000000` | `0.000000` |
| `16` | `0.542837` | `0.834821` | `0.000000` | `0.000000` |

**Interpretation:** Both acquired computation in $P$ (`eff_rank <= 4` in `E_post` and rank `2–4` sufficiency above) AND immediate reader sensitivity operate inside a compact low-rank manifold — **`k=2` captures >98.5% of soft predictions (`TV 0.008–0.015`), and `k=4` matches rank-16 to `3.5e-4` TV and `0.5%` action error!**
