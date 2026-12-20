# REGULATOR ABLATION & SENSITIVITY ATLAS (`Stage E5`)

## 1. Ablations on `E2_localized_crossover` (`120` paired eps)
| Ablation | Deployable Safe | Step Loss | Valid Cov | Prot Err | Deadline Misses | Switches | Mig Bytes |
|---|---|---:|---:|---:|---:|---:|---:|
| `none_full_efo` | `True` | `0.02300` | `0.9712` | `0.0000` | `0.00` | `10.41` | `1332.3` |
| `no_closure_filter` | `True` | `0.05549` | `0.7853` | `0.0000` | `0.00` | `0.00` | `0.0` |
| `no_cost_gate` | `True` | `0.02286` | `0.9710` | `0.0000` | `0.00` | `10.52` | `1346.1` |
| `no_viability_fallback` | `True` | `0.02300` | `0.9712` | `0.0000` | `0.00` | `10.41` | `1332.3` |
| `no_inquiry` | `True` | `0.03513` | `0.9037` | `0.0000` | `0.00` | `10.41` | `1332.3` |
| `no_sched` | `True` | `0.07977` | `0.9712` | `0.0000` | `60.94` | `10.41` | `1332.3` |
| `no_recovery` | `False` | `0.16884` | `0.9266` | `0.0513` | `0.00` | `10.41` | `1332.3` |
| `no_auth_guard` | `False` | `0.28620` | `0.9712` | `0.0877` | `0.00` | `10.41` | `1332.3` |

## 2. Sensitivity Regimes on `E2_localized_crossover`
| Cost Scale | `fixed_plus_inq` | `opt_static_hybrid` | `simple_local` | `streaming_global` | `efo_candidate` |
|---|---:|---:|---:|---:|---:|
| `flat_xii_legacy` | `0.05549` | `0.05549` | `0.07041` | `0.04527` | **`0.02363`** |
| `half_op` | `0.05215` | `0.05215` | `0.03952` | `0.02771` | **`0.01827`** |
| `double_op` | `0.06216` | `0.06216` | `0.07663` | `0.08037` | **`0.03245`** |
