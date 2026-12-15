# ELASTIC RESOURCE ORGANIZATION ATLAS (`Stage C`)

Three genuine organizational mechanisms (`C1` density, `C2` bounded-spare redundancy, `C3` write contention split/merge) tested with identical public telemetry and EDF scheduling.

## `C3` Write-Contention Split/Merge Summary (`120` paired eps)
| Policy | Mean Step Loss | Mig Bytes | Switches | Contention Defers |
|---|---:|---:|---:|---:|
| `static_all_sparse` | `0.04790` | `0.0` | `0.00` | `54.42` |
| `static_all_dense` | `0.01400` | `0.0` | `0.00` | `0.00` |
| `optimized_static_hybrid` | `0.02010` | `0.0` | `0.00` | `17.88` |
| `simple_local_adaptive` | `0.00734` | `1043.2` | `10.87` | `2.12` |
| `global_ccor` | `0.01447` | `384.0` | `1.00` | `0.59` |
| `streaming_global` | `0.01447` | `384.0` | `1.00` | `0.59` |
| `efo_candidate` | `0.00740` | `583.2` | `6.08` | `2.04` |
| `sham` | `0.04790` | `0.0` | `0.00` | `54.42` |

## Key Stage C Discoveries
- **`C1` Density:** Static hybrid wins/ties on stationary mixed densities; selective local wins ONLY when localized hotsets migrate persistently.
- **`C2` Bounded-Spare Redundancy:** Selective spare relocation (`cap=1,2`) cuts step loss sharply under `independent_hot_shift`, shows zero advantage under `fixed_count_uniform`, and fails to rescue multi-group `correlated_shared_fault` bursts.
- **`C3` Contention Regrouping:** Isolating hot write lanes dynamically cuts contention defers beyond EDF scheduling alone, while global regrouping pays unnecessary all-group migration bytes.
