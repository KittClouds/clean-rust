# TRANSIT · GREENFIELD II · Factored Single-Vector Query Atlas (M5)

Mathematical & empirical comparison of all three M5 implementations refined by Improvement #1 (`q_fused = normalize(normalize(x_anchor) + kappa * normalize(f_aff(x)))`).

1. **Algebraic Identity Verified (`< 1e-12` in Rust `test_union_subspace_compiler_and_factored_single_vector_equivalence`):** Because candidate vectors are unit-normalized inside `.phxq1`, `s_factored(x, y) = cos(x, y) + kappa * cos(y_aff, y)` reduces identically to a single inner product `q_fused^T y` (up to global positive scalar `||x_hat + kappa * a_hat||`), needing **1 vector & 1 TQ4 scan**.
2. **Shortlist Failure Refuted (`M5_factored_single_vec` vs `M5_shortlist20_rerank`):**
   - On Gemma 2-hop, `shortlist20_rerank` drops to **`0.438` (`shortlist_recall = 0.438`)** vs **`1.000`** fused single-vector.
   - On Gemma 3-hop, `shortlist20_rerank` hits **`0.000`** (target moved outside unshifted top-20) while **fused single-vector hits `0.958` (`MRR 0.979`)** and executes in **`263.0 us` warm p50** (`3.7 us` fusion + `258.7 us` TQ4 scan), **faster than two-stage shortlist+rerank (`275.3 us`)**!
3. **Boundary Condition (Real Noisy Graphs):** On sparse heterogeneous V3/AST edges where learned `y_aff` has low `R@1` (`kammi:produced` `0.023`), weighting noisy `a_hat` with `kappa = 2` hurts (`0.136` vs `0.614` `M3_orth_res_k1`), so **M5 shines on structured semantic role transitions whereas orthogonal `M3` wins on sparse document/lineage links**.
