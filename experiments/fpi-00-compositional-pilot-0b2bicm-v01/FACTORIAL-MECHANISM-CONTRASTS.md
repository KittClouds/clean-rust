# FPI-00 Stage 0B.2B-I-CM — Factorial Mechanism Contrasts (`Gate 18`, `4,000`-Replicate Paired Cluster Bootstraps)

Paired cluster resampling (`n_clusters = 27` `DEV_TUNE` rules, `4,000` replicates) across both branches and seeds (`CLL` improvement is negative `mean_diff`).

## 1. Branch K Trained Models Evaluated on `TUNE_K`

| Seed | Contrast | Acc Diff (`95% CI`) | CLL Diff (`95% CI`) | Scientific Interpretation |
|---|---|---|---|---|
| `20261204` | `M10 - M00` (Struct, no aux) | `+0.09896 [+0.0422, +0.1615]` | `-0.04806 [-0.0861, -0.0160]` | Modest gain (s1204 only; still `< 0.45`) |
| `20261204` | `M11 - M01` (Struct, w/ aux) | **`+0.23958 [+0.1111, +0.3634]`** | **`-0.34787 [-0.5155, -0.1794]`** | Strong structure gain when aux guides `C_omega` |
| `20261204` | `M01 - M00` (Aux, orig readout) | `+0.07870 [+0.0475, +0.1169]` | `-0.03900 [-0.0789, -0.0112]` | Aux teaches `b` cleanly; `out_head` caps `< 0.40` |
| `20261204` | `M11 - M10` (Aux, comp readout) | **`+0.21933 [+0.0584, +0.3733]`** | **`-0.33881 [-0.5252, -0.1493]`** | Aux escapes uniform saddle (`Decision B`) |
| `20261204` | `Interaction (M11-M10-M01+M00)` | `+0.14063 [-0.0133, +0.2975]` | **`-0.29981 [-0.4872, -0.1199]`** | Super-additive synergy in proper loss (`CI < 0`) |
| `20261205` | `M10 - M00` (Struct, no aux) | `+0.00926 [-0.0307, +0.0521]` | `-0.01174 [-0.0280, +0.0007]` | Null (stuck near uniform saddle) |
| `20261205` | `M11 - M01` (Struct, w/ aux) | **`+0.15741 [+0.0168, +0.3038]`** | **`-0.26183 [-0.4319, -0.0980]`** | Consistent strong `Decision B + D` benefit |
| `20261205` | `M01 - M00` (Aux, orig readout) | `+0.07813 [+0.0231, +0.1360]` | `-0.03870 [-0.0583, -0.0209]` | Replicates `s20261204` |
| `20261205` | `M11 - M10` (Aux, comp readout) | **`+0.22627 [+0.1065, +0.3507]`** | **`-0.28879 [-0.4531, -0.1288]`** | Confirms aux necessity under `conv3` |
| `20261205` | `Interaction (M11-M10-M01+M00)` | **`+0.14815 [+0.0110, +0.2951]`** | **`-0.25009 [-0.4165, -0.0976]`** | Significant synergy on BOTH acc & CLL! |

## 2. Branch R Trained Models Evaluated on `TUNE_R` (And Cross `K -> R`)

All `5` contrasts within `Branch R` on `TUNE_R` AND all `K -> R` cross-regime contrasts cover `0` on accuracy (`mean_diff` within `[-0.0145, +0.0185]`) and zero meaningful proper-loss gains (`[-0.0166, +0.0124]`), establishing complete failure on arbitrary non-canonical rank-`5` support (`Decision C` & `Decision F`).
