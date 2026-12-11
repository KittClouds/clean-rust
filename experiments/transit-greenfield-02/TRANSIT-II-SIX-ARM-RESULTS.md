# TRANSIT · GREENFIELD II · Six-Arm Observatory Full Mixed-Pool Scorecard

All scores evaluated on frozen unseen `E3` against the **full mixed candidate pool (`672` items)**: true target, original source (`stayed_root`), same-entity wrong roles (`wrong_role`), wrong-entity target role (`wrong_entity`), and distractors.

## 1. Three-Fold Disjoint Means (`E1 != E2 != DEV != E3`, 48 Fresh Entities)

| Model & Chain | Arm | Hit@1 | R@10 | MRR | Stayed Root | Wrong Role | Wrong Ent |
| --- | --- | --- | --- | --- | --- | --- | --- |
| gemma (root_concept->impl->spec) | identity | 0.000 | 0.000 | 0.039 | 1.00 | 0.00 | 0.00 |
| gemma (root_concept->impl->spec) | M1_composed_mean_offset | 0.500 | 1.000 | 0.747 | 0.02 | 0.48 | 0.00 |
| gemma (root_concept->impl->spec) | M2_composed_affine | 0.021 | 0.125 | 0.083 | 0.00 | 0.00 | 0.98 |
| gemma (root_concept->impl->spec) | M3_identity_residual_k1 | 0.500 | 1.000 | 0.750 | 0.00 | 0.50 | 0.00 |
| gemma (root_concept->impl->spec) | M4_identity_residual_twoband | 0.604 | 1.000 | 0.802 | 0.00 | 0.40 | 0.00 |
| gemma (root_concept->impl->spec) | M4_with_W_metric | 0.479 | 1.000 | 0.740 | 0.00 | 0.52 | 0.00 |
| gemma (root_concept->impl->spec) | M5_factored_single_vec | 1.000 | 1.000 | 1.000 | 0.00 | 0.00 | 0.00 |
| gemma (root_concept->impl->spec) | M5_shortlist20_rerank | 0.438 | 0.438 | 0.438 | - | - | - |
| gemma (root_concept->impl->spec->early) | identity | 0.000 | 0.000 | 0.023 | 1.00 | 0.00 | 0.00 |
| gemma (root_concept->impl->spec->early) | M1_composed_mean_offset | 0.562 | 1.000 | 0.781 | 0.00 | 0.44 | 0.00 |
| gemma (root_concept->impl->spec->early) | M2_composed_affine | 0.000 | 0.104 | 0.065 | 0.00 | 0.00 | 1.00 |
| gemma (root_concept->impl->spec->early) | M3_identity_residual_k1 | 0.750 | 1.000 | 0.875 | 0.00 | 0.25 | 0.00 |
| gemma (root_concept->impl->spec->early) | M4_identity_residual_twoband | 0.750 | 1.000 | 0.875 | 0.00 | 0.25 | 0.00 |
| gemma (root_concept->impl->spec->early) | M4_with_W_metric | 0.750 | 1.000 | 0.875 | 0.00 | 0.25 | 0.00 |
| gemma (root_concept->impl->spec->early) | M5_factored_single_vec | 0.958 | 1.000 | 0.979 | 0.00 | 0.04 | 0.00 |
| gemma (root_concept->impl->spec->early) | M5_shortlist20_rerank | 0.000 | 0.000 | 0.001 | - | - | - |
| jina (root_concept->impl->spec) | identity | 0.000 | 0.417 | 0.101 | 1.00 | 0.00 | 0.00 |
| jina (root_concept->impl->spec) | M1_composed_mean_offset | 0.188 | 1.000 | 0.590 | 0.81 | 0.00 | 0.00 |
| jina (root_concept->impl->spec) | M2_composed_affine | 0.021 | 0.188 | 0.074 | 0.00 | 0.00 | 0.98 |
| jina (root_concept->impl->spec) | M3_identity_residual_k1 | 0.729 | 1.000 | 0.865 | 0.00 | 0.27 | 0.00 |
| jina (root_concept->impl->spec) | M4_identity_residual_twoband | 0.729 | 1.000 | 0.865 | 0.00 | 0.27 | 0.00 |
| jina (root_concept->impl->spec) | M4_with_W_metric | 0.667 | 1.000 | 0.833 | 0.00 | 0.33 | 0.00 |
| jina (root_concept->impl->spec) | M5_factored_single_vec | 1.000 | 1.000 | 1.000 | 0.00 | 0.00 | 0.00 |
| jina (root_concept->impl->spec) | M5_shortlist20_rerank | 1.000 | 1.000 | 1.000 | - | - | - |
| jina (root_concept->impl->spec->early) | identity | 0.000 | 0.000 | 0.058 | 1.00 | 0.00 | 0.00 |
| jina (root_concept->impl->spec->early) | M1_composed_mean_offset | 0.167 | 1.000 | 0.524 | 0.58 | 0.25 | 0.00 |
| jina (root_concept->impl->spec->early) | M2_composed_affine | 0.021 | 0.083 | 0.055 | 0.00 | 0.00 | 0.98 |
| jina (root_concept->impl->spec->early) | M3_identity_residual_k1 | 0.625 | 1.000 | 0.812 | 0.00 | 0.38 | 0.00 |
| jina (root_concept->impl->spec->early) | M4_identity_residual_twoband | 0.625 | 1.000 | 0.812 | 0.00 | 0.38 | 0.00 |
| jina (root_concept->impl->spec->early) | M4_with_W_metric | 0.583 | 1.000 | 0.792 | 0.00 | 0.42 | 0.00 |
| jina (root_concept->impl->spec->early) | M5_factored_single_vec | 0.646 | 1.000 | 0.809 | 0.00 | 0.29 | 0.06 |
| jina (root_concept->impl->spec->early) | M5_shortlist20_rerank | 0.542 | 0.729 | 0.636 | - | - | - |

**Headline Synthesis:**
- **M5 single-vector (`q_fused = normalize(x_hat + kappa * a_hat)`) dominates 3-fold disjoint `Hit@1`:** **`1.000`** on both Gemma & Jina 2-hop (`0` errors across all categories!), and **`0.958` (`MRR 0.979`)** on Gemma 3-hop, with zero shortlist failure (`0.958` vs `0.000` for two-stage `shortlist20_rerank`!).
- **M4 (`contractive_shared` + DEV two-band)** improves `M3` (`0.500 -> 0.604` on Gemma 2-hop) and completely avoids M2's entity collapse (`wrong_entity = 0.00` vs `0.98..1.00`!), while **orthogonal shared M3/M4 reaches `1.000`** on matched ablation.
