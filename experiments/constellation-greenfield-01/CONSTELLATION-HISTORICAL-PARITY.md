# CONSTELLATION · HISTORICAL HYBRID RECONSTRUCTION (`C01`)

Verified directly against pinned `experiments/phoenix-hybrid-01/src/geometry.rs` and `phoenix-hyperbolic/src/hybrid_space.rs` + `poincare.rs`.

## Exact Reproduction on `H0-SCALE` (`5,040` spans, `24` answerable queries)
| Method | `R@10` | `MRR@10` | `nDCG@10` | Max nDCG Diff vs Pinned JSON |
|---|---:|---:|---:|---:|
| `geom_sphere_cosine` | 0.5833 | 0.5747 | 0.477597 | `0.000000` |
| `geom_poincare_c100` (768D ball) | 0.1458 | 0.2639 | 0.164981 | `0.000000` |
| `geom_poincare_c100_factorized` | 0.1458 | 0.2639 | 0.164981 | `0.000000` |
| `geom_hybrid_interior` (768D dup) | 0.6111 | 0.6254 | 0.525567 | `0.000000` |
| `geom_hybrid_interior_factorized` | 0.6111 | 0.6254 | 0.525567 | `0.000000` |
| `geom_cos_plus_depth_ctrl` | 0.6250 | 0.6952 | 0.553661 | `0.000000` |
| `ctrl_equal_radius_hybrid` (`hd == hq`) | 0.5833 | 0.5747 | 0.477597 | (exact Sphere Cosine) |
| `ctrl_root_degeneracy_poincare` (`hq = 0`) | 0.0000 | 0.0000 | 0.000000 | Zero angular signal |
| `ctrl_depth_only_l1` (`w_s = 0`) | 0.0000 | 0.0000 | 0.000000 | Zero lexical/semantic discrimination |

## Anatomical Explanation of Historical Behavior
1. **Semantic Direction Duplication:** `HybridPoint::from_embedding_and_depth` placed normalized semantic vectors on both `semantic_direction` and `poincare = r(h) * u`. Every `dim`-wide coordinate inside `poincare_distance` collapses exactly to $\cosh(\kappa d_H) = \cosh(\kappa(h_q - h_d)) + \sinh(\kappa h_q)\sinh(\kappa h_d)(1 - s)$.
2. **Inherited `depth_scale` Mismatch Discovery:** In `phoenix-hybrid-01/src/geometry.rs` lines 254, 277, and 337, span points `hybrid_pts_c1` were instantiated with `depth_scale = 0.45`, while the query `q_hp` used `HybridSpaceConfig::default()` (`depth_scale = 1.0`, `q_depth = 0.5`).
3. **Why Shallow Depth Helped `geom_cos_plus_depth_ctrl` (`0.5537` vs `0.4776`):** Gold relevant spans had lower heading depth (`mean = 0.743`) than non-gold spans (`1.432`), acting as a corpus-level depth prior rather than semantic hierarchy coupling.
4. **Native Economy Gain:** Dropping the duplicated 768D Poincaré vector saves `15.48 MB` and cuts Rust release scan p50 from `5264.3 us` to `1896.4 us`.
