# CONSTELLATION · PRESERVED NEGATIVE RESULTS & BOUNDARIES

1. **Lorentz Gradient Fitting vs Euclidean / Exact Tree LCA on Shallow ASTs (`C03`):** Without hierarchical initialization or deep branching (`depth <= 4`), Lorentz `k=8` reached only `pearson_r = 0.2317` (`RMSE = 3.18`) vs MDS-Euclidean `k=8` (`r = 0.9591`, `RMSE = 0.609`) and integer exact tree LCA (`3.7 us`, `r = 1.000`).
2. **Quadratic Interaction Overfitting on Natural Queries (`B6` vs `B4`):** Held-out quadratic interaction (`S_1`) degraded `H0-SCALE` nDCG@10 from `0.6416` (`B4`) to `0.6189` (`B6`). Interaction must remain gated behind held-out failure of additive `S_0`.
3. **Candidate Missingness Reordering (`CP-08`):** Naive per-candidate weight renormalization reverses rankings and rewards absent geometry (`0.35 -> 0.70` vs `0.50`).
4. **Root-Radius Degeneracy & Historical `depth_scale` Mismatch (`C01`):** `hq = 0` gives exact `0.000` Poincaré discrimination; historical `phoenix-hybrid-01/src/geometry.rs` mixed `depth_scale = 0.45` (spans) with `1.0` (queries).
5. **Dual-Side Pruning Economics Floor:** When structural verification is already tiny (`3.7 us` exact LCA), maintaining pruning intervals costs more than scanning all cheap candidates directly.
6. **Natural-Text Extrapolation & Live Plug Boundary:** Zero natural-prose extrapolation claim beyond tested corpora (`H0-SCALE` + `Kammi V3`); `LongMemEval-S` Plug CUDA endpoint was offline locally so modern ORRÆA remains frozen `B0` reference without live re-run.
