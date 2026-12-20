# CONSTELLATION · COMPUTATIONAL ORGAN INVENTORY (`constellation-kernels`)

Pure-Rust standalone organs (`crates/constellation-kernels`, Clippy `-D warnings` clean, `3/3` release parity tests pass):

| Organ | Source Module | Responsibility & Verified Envelope |
|---|---|---|
| `HistoricalHybridFactorization` | `src/historical_hybrid.rs` | Stabilized scalar factorization eliminating 768D Poincaré duplication (`2.78x` faster, `0 B` extra storage) |
| `StructuralSidecarF16` | `src/structural_sidecar.rs` | Compact FP16 `k+1` hyperboloid coordinate store (`18 B/item` at `k=8`, `0.59%` of semantic FP32) |
| `LorentzQueryCompiler` | `src/structural_sidecar.rs` | Query-side `J = diag(-1,1..)` sign transformation (`0.2 us` warm p50) |
| `exact_tree_distance` | `src/structural_sidecar.rs` | Exact LCA integer tree scan (`3.7 us` warm p50 for 5,040 spans — retained primary non-hyperbolic baseline) |
| `FactorFeasibilityOracle` | `src/feasibility.rs` | Exact two-phase simplex maximin solver (`55.1 us` warm p50 on 64×4) + leave-one-out `delta_i` |
| `DualCompetitorWitness` | `src/feasibility.rs` | Carathéodory `<= m+1` convex competitor mixture explaining infeasibility (`< 1e-15` duality gap) |
| `RobustWeightPolytope` | `src/feasibility.rs` | Interval/uniform-error robust margin solver (`s_t^lo - s_j^hi`) |
| `PartialFactorQuery` | `src/feasibility.rs` | Explicit `Option<f64>` missing-factor policies distinguishing global query disable vs candidate interval propagation |
| `FactorSupportBound` | `src/feasibility.rs` | Exact certified `[L, U]` Top-K pruning (`100%` Top-10 match, `68.0%` pruned) |
| `ProductQueryCompiler` | `src/coupling_and_product.rs` | Same-space head fusion (`1.3 us` p50) & weighted independent block query compilation |
| `BoundedFactorCoupling` | `src/coupling_and_product.rs` | Operator-norm-bounded (`||K||_2 < 1`) SPD local coupling & bilinear interaction (`10.3 us` p50) |
| `FactorActivationPolicy` | `src/coupling_and_product.rs` | Marginal utility-per-cost factor recruitment controller |
