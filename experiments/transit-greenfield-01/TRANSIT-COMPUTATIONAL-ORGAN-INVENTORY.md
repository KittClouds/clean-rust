# TRANSIT · GREENFIELD I · Computational Organ Inventory

Implemented in standalone crate `transit-kernels` (`C:/code land/clean-rust/experiments/transit-greenfield-01/crates/transit-kernels`, Clippy clean `-D warnings`, `5/5` parity tests passing in `0.17s`):

| Organ / Type | Location | Responsibility | Disposition |
| --- | --- | --- | --- |
| `SpectralChannel` | `spectral.rs` | Mean-centered rank-`r` heterogeneous transport & `station_notch_coupling` (`16.5 us` at 768D r=16) | **SURVIVOR (Role / Cross-Producer)** |
| `AffineTransport` & `DenseMap` | `spectral.rs` | Multi-hop linear+bias map composition & `<1e-12` 4-hop equivalence | **SURVIVOR (Role Disambiguation)** |
| `ObservabilityGramian` | `spectral.rs` | `G_obs = sum H_i^T H_i` & task null-space residual detection | **SURVIVOR** |
| `ImplicitPosteriorWoodbury` | `info.rs` | Exact `r x r` dual Cholesky `Sigma_post` & logdet MI without `d x d` inversion (`99.6 us` at 768D r=16) | **SURVIVOR** |
| `ConditionalInnovationGls` | `info.rs` | Joint covariance GLS Fisher restoring 95% calibration (`0.951` MC / `1.000` real vs `0.248` / `0.583` naive) | **PRIMARY SURVIVOR** |
| `greedy_select_budgeted` | `info.rs` | Budget-constrained `Delta I / c` and `Delta MSE_L / c` selector (`98.7%..99.3%` optimal MI) | **SURVIVOR (with GLS correlation guard)** |
| `RegionDescriptorF32` / `F16` | `region.rs` | Certified `min(1, U_sphere, U_split)` upper bound (`0` violations) | **RESEARCH-ONLY / DEFERRED (Loses to TQ4 on real diffuse N=5,040)** |
