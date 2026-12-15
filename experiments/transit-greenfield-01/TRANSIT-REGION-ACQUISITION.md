# TRANSIT · GREENFIELD I · T07 Region Support Bounds & TQ4 Comparison

Exact branch-and-bound Top-10 upper bounds `min(1, U_sphere, U_split)` benchmarked in native release Rust (`transit-harness bench-t07`) on real `h0_scale` (`5,040` spans across `469` natural docs and `64` spherical clusters) vs SIMD exact `f32` and mmap-verified `phoenix-turboquant` `.b4.phxq1` (`TQ4`).

## 1. Synthetic Separation (`P2-05`: `4096 x 768D`, `rank = 8`)

- **Low-rank synthetic cluster (`rho_perp = 0.008`):** `0` soundness violations; `U_split` strictly tightens `U_sphere` on **`100.00%`** of queries (`mean_sph = 0.7008` -> `mean_spl = 0.3039`).
- **Diffuse synthetic cluster:** `0` violations; split wins `0.00%` (`mean_sph = 0.6162`).

## 2. Empirical `h0_scale` (`5,040` spans) Economics — Negative Result Against `TQ4` / SIMD `f32`

| Model | Partition | Regs | Rk | Exact p50 (us) | TQ4 p50 (us) | RegF32 Cold | RegF32 Warm | RegF16 Warm | Kept (Sph->Split) | Split Tightens | F16 Bytes | TQ4 Bytes | Viol (32/16) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| gemma300_q4 | doc_groups_natural | 469 | 4 | 501.4 | 285.7 (R@10=0.950) | 8524.7 | 4939.5 | 6810.2 | 0.987 -> 0.912 | 0.660 | 4331684 | 1996352 | 0/0 |
| gemma300_q4 | spherical_clusters_64 | 64 | 8 | 482.1 | 291.6 (R@10=0.950) | 7376.7 | 3967.9 | 4330.8 | 1.000 -> 0.997 | 0.155 | 984320 | 1996352 | 0/0 |
| jina_v5_nano_q4f16 | doc_groups_natural | 469 | 4 | 425.6 | 251.4 (R@10=0.950) | 8463.2 | 4983.9 | 6629.0 | 0.987 -> 0.911 | 0.652 | 4331684 | 1996352 | 0/0 |
| jina_v5_nano_q4f16 | spherical_clusters_64 | 64 | 8 | 390.7 | 255.0 (R@10=0.950) | 7527.0 | 3962.9 | 4490.2 | 1.000 -> 1.000 | 0.079 | 984320 | 1996352 | 0/0 |
| bge_small_q | doc_groups_natural | 469 | 4 | 260.2 | 247.7 (R@10=0.879) | 4045.6 | 2350.1 | 3303.9 | 0.987 -> 0.914 | 0.306 | 2170532 | 1028672 | 0/0 |
| bge_small_q | spherical_clusters_64 | 64 | 8 | 264.0 | 219.0 (R@10=0.879) | 3567.7 | 1890.2 | 2131.4 | 1.000 -> 0.993 | 0.100 | 492800 | 1028672 | 0/0 |

**Honest Verdict:** On real `5,040`-span embeddings (`centered_eff_rank = 82.4..103.1`), `RegionDescriptorF32` and `RegionDescriptorF16` guarantee **`0` violations** and **`1.000` Top-10 recall**, and `U_split` tightens `U_sphere` on up to **`66.0%`** of query-doc pairs, reducing kept items from **`98.7% -> 91.2%`**. However, `91.2%` candidate retention means region scan+overhead takes **`3,968..6,810 us`** vs **`248..501 us`** for `TQ4` (`0.879..0.950` agreement) and SIMD `f32`, while `F16` descriptors use `2.1x..4.3x` the RAM of `TQ4`.
