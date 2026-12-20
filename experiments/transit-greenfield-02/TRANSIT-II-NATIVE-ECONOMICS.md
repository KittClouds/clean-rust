# TRANSIT · GREENFIELD II · Complete Native Rust Acquisition Economics

Measured in release mode (`D:/transit-greenfield-02-target/release/transit-ii-harness.exe bench-economics`) on `h0_scale` (`5,040 x 768D`, `.b4.phxq1` `TQ4`, `rank = 16`).

| Stage / Mechanism | Cold Latency (`us`) | Warm p50 (`us`) | Warm Mean (`us`) | Memory (bytes) |
| --- | --- | --- | --- | --- |
| `VerifiedQuantizedIndex::open` | `1847.6` | - | - | `1996352` (`TQ4`) |
| `SharedSubspacePath::compile` (2-hop) | `153.9` | - | - | `53248` (`F32 eq`) |
| `ResidualCovarianceModel::fit` (`56D, N=100`) | `194.1` | - | - | - |
| `TQ4 search_into` (baseline `k=10`, `5,040`) | `1097.8` | `258.7` | `271.6` | `1996352` |
| `FactoredQueryCompiler::fuse` (`M5` prep only) | - | **`3.7`** | `4.98` | `0` extra index |
| **End-to-End `M5` Single-Vector + `TQ4`** | - | **`263.0`** | `275.8` | `TQ4 + 1 affine map` |
| **End-to-End `M4` Residual Path + Band + `TQ4`** | - | **`292.1`** | `302.2` | `53.2 KiB` (`F32` path) |
| Two-Stage `Shortlist(20)` + Exact Rerank | - | `275.3` | `289.6` | Requires `15.48 MB` F32 slab |
| `conditional_gls_select` (`7 x 8D = 56D`) | - | **`150.1`** | `162.2` | `~25 KB` (`56x56` SPD) |
