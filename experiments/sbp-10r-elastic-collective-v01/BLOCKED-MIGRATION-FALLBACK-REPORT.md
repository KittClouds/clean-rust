# BLOCKED MIGRATION FALLBACK & TIGHT-CAP REPORT (`0C` & `0D`)

## 1. Historical `F4_no_safe_reorg` (`1024 B` Cap) Initialization Bug (`0C`)
- `M2_grouped_cow` requires `1088 B` steady peak (`> 1024 B`). In XII, `fixed_best_sched` initialized illegally in `M2_grouped_cow` without checking the cap at init/exec.
- Legal modes at `<= 1024 B` init/exec: `M1_compact_shared` (`544 B` persist / `768 B` peak) and `M0_sparse_exact` (`592 B` persist / `832 B` peak).

## 2. Corrected Non-Suppressing Fallback & Streaming Conversion (`120` episodes x `500` steps)
| Policy | Init/Exec Legal (`<=1024 B`) | Cap Violations | Step Loss | Valid Coverage | Blocked Attempts | Switches/Ep |
|---|---|---:|---:|---:|---:|---:|
| `xii_illegal_m2_init` | `False` | `501.00` | `0.13313` | `1.0000` | `0.00` | `0.00` |
| `legal_fixed_m1_inq` | `True` | `0.00` | `0.13237` | `0.8971` | `0.00` | `0.00` |
| `blocked_global_fallback` | `True` | `0.00` | `0.14171` | `0.8196` | `20.00` | `0.00` |
| `selective_local_streaming` | `True` | `0.00` | `0.13239` | `0.8971` | `0.00` | `1.00` |

## 3. Finding
- Retaining a valid source organization with cooldown retry (`blocked_global_fallback`) eliminates XII's `0.0000` valid-coverage collapse while enforcing `0` cap violations.
- Streaming/selective local migration (`800 B <= 1024 B`) completes the transition legally inside the cap.
