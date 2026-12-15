# Crossed Identifiability/Validity x Geometric Feasibility (`C4`)

| Cell | Blind Feasibility-Only Harm | IVF-Gated Acc | IVF Commit Cov | Sparse No-Geom Acc |
|---|---:|---:|---:|---:|
| IVF_1_valid_feasible | 0.0000 | 1.0000 | 1.0000 | 1.0000 |
| IVF_2_valid_infeasible | 0.0000 | 1.0000 | 0.0000 | 0.0000 |
| IVF_3_identifiable_invalid_feasible | 1.0000 | 1.0000 | 0.0000 | 1.0000 |
| IVF_4_ambiguous_feasible | 1.0000 | 1.0000 | 0.0000 | 1.0000 |
| IVF_5_ambiguous_infeasible | 0.0000 | 1.0000 | 0.0000 | 1.0000 |

Key finding (`IVF_3_identifiable_invalid_feasible` vs `IVF_2_valid_infeasible`): a geometrically feasible operator pushes invalid data cleanly (`blind harm = 1.0000`), while an epstemically valid update fails if geometrically in-span (`sparse_epistemic_no_geom_acc = 0.0000`). Both must pass (`P(I,V,F|H)`).
