# TRANSIT · GREENFIELD II · Computational Organ Inventory

All native organs implemented in `crates/transit-ii-kernels` (`Clippy -D warnings` clean, `3/3` dense/contraction/GLS parity tests passing in `0.01 s`) and benchmarked in `transit-ii-harness`:

| Organ | Responsibility | Disposition |
| --- | --- | --- |
| `FactoredQueryCompiler` | Exact single-vector fusion `q_fused = normalize(x_hat + kappa * a_hat)` (`3.7 us` prep, `263.0 us` E2E TQ4, `1.000` 2-hop) | **PRIMARY SURVIVOR (Semantic Roles)** |
| `CenteredResidualTransport` | Shared-basis `x + b + V(K-I)V^T(x - mu_in)` (`orthogonal_shared` `1.000` role/entity, best on sparse `kammi`/`h0_scale` missing edges) | **PRIMARY SURVIVOR (General / Missing-Edge)** |
| `SharedSubspacePath` | Exact multi-hop path compilation `M_pi = I + V(K_pi - I)V^T` + `t_i` (`< 1e-12` parity, `31.3 us` warm, `53.2 KiB` F32) | **PRIMARY SURVIVOR** |
| `RelationalExitBand` | Training-derived two-band exit normalization (`M4` lift `+10.4 pp` over unweighted `M3` under contractive `K`) | **SURVIVOR (when contractive `K` used)** |
| `UnionSubspaceCompiler` | Incremental MGS union compiler (`< 1e-11` dense parity) | **SURVIVOR (varying bases)** |
| `BiSubspaceTransport` | Uncontractive `U != V` control (`||M||_op > 1` documented) | **DIAGNOSTIC CONTROL ONLY** |
| `ConditionalGlsSelector` | Conditional innovation `(B, H', R')` selector (`150.1 us` p50, `0.00` dup rate, `-36.8%` MSE on `gf2_observatory`) | **PRIMARY SURVIVOR (requires `N_cal > P` shrinkage guard)** |
