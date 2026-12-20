# COMPOSITION-RESOURCE-FRONTIER · FIREFLY X (`SBP-08`)

## 1. Stage C Cooperative Frontier (`120` Paired Eval Traces, Norm Utility vs Bytes)

| Arm | Deployable | Norm Util | Valid Cov | Msg B | Persist B | Total Envelope Class |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| `A_only_id` | True | -0.1873 | 0.9917 | 16.0 | 0 | `bounded_36B` |
| `B_only_auth_feas` | True | -0.0654 | 0.4254 | 24.0 | 0 | `bounded_36B` |
| `full_history_replay` | True | +0.0786 | 0.9917 | 162.4 | 512 | `heavy_replay` |
| `neither_noop` | True | -0.0256 | 0.0000 | 0.0 | 0 | `bounded_36B` |
| `oracle_diagnostic` | False | +0.1022 | 0.9917 | 0.0 | 0 | `oracle` |
| `parallel_conjunction` | True | +0.0382 | 0.8324 | 32.0 | 12 | `bounded_36B` |
| `serial_A_then_B` | True | -0.0525 | 0.5737 | 28.0 | 36 | `bounded_36B` |
| `serial_B_to_A` | True | -0.0176 | 0.1977 | 24.0 | 0 | `bounded_36B` |
| `sham_extra_overhead` | True | +0.0549 | 0.8324 | 96.0 | 512 | `heavy_replay` |
| `typed_cooperative` | True | +0.0786 | 0.9917 | 28.0 | 36 | `bounded_36B` |
| `unified_full_atomic` | True | +0.0786 | 0.9917 | 0.0 | 36 | `bounded_36B` |
| `unified_simple_atomic` | True | +0.0549 | 0.8324 | 28.0 | 12 | `bounded_36B` |

## 2. Pareto Frontier Takeaways

- `typed_cooperative` achieves `norm_util = +0.0786`, `0.0000` protected errors, `36B` persistent version state, and `28.0B/msg` bandwidth — strictly Pareto-dominating `full_history_replay` (`162.4B/msg`, `512B` persist) at identical accuracy & utility.
- Compared against `unified_full_atomic` (`+0.0786`, `0.0B` inter-module msg, `36B` persist), modular separation pays `+28.0B/msg` interface overhead in exchange for composable causal inspection and held-out combination reuse.
- `sham_extra_overhead` (`96.0B/msg`, `512B` persist) gains `0.0000` over `unified_simple_atomic` (`+0.0549`), proving extra memory/traffic alone produces zero utility gain.
