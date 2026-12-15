# COMPLETE RESOURCE FRONTIER — `sbp-10r-elastic-collective-v01`

Real serialized `bytearray` and modeled persistent/peak bytes across all budgets & `K`:

| Stage / Regime | Organization / Policy | Persist Bytes | Peak Bytes (`B_peak`) | Cap Enforced | Bytes Moved / Ep | Step Loss |
|---|---|---:|---:|---:|---:|---:|
| `Stage B (1/8, K=8)` | `selective_regional` | `688` | `916` | `1024` | `60` | `-` |
| `Stage B (1/8, K=8)` | `bounded_streaming_global` | `688` | `1028` (`Blocked@1024`) | `1024` | `480` | `-` |
| `Stage B (1/8, K=8)` | `dup_and_migrate` | `688` | `1612` (`Blocked@1024`) | `1024` | `480` | `-` |
| `Stage E2 (K=8)` | `fixed_plus_inquiry` | `944` | `944` | `2048` | `0.0` | `0.05549` |
| `Stage E2 (K=8)` | `optimized_static_hybrid` | `944` | `944` | `2048` | `0.0` | `0.05549` |
| `Stage E2 (K=8)` | `streaming_global` | `944..1392` | `1392` | `2048` | `1024.0` | `0.04527` |
| `Stage E2 (K=8)` | `efo_candidate` | `944..1392` | `1448` | `2048` | `1332.3` | `0.02300` |
| `Stage E5 (1024B cap)` | `efo_candidate` | `<=992` | `944` | `1024` | `0.0` | `0.05343` |
