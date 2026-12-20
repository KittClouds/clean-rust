# COLLECTIVE-RESOURCE-REGULATION-ATLAS · FIREFLY XII (`SBP-10 Stage C`)

## 1. Exact KKT Shadow-Price vs Nonconcave Discrete Enumeration (`C3`)

- Concave KKT (`w=[1,2,3,4], B=10`): `lambda* = 0.714286`, `b* = [0.4, 1.8, 3.2, 4.6]`, max KKT residual `0.00e+00`.
- Discrete nonconcave step threshold (`cap=4`, need `>=3`): equal split `(2,2)` yields utility `0`, discrete integer optimum `(4, 0)` yields `10`.

## 2. Collective Scheduling, Deadlines & Infeasible Overload Separation (`C2` & `C4`)

| Scenario | Overloaded | Policy | Throughput Frac | Worst-Role Succ | Deadline Misses | Collisions | Coord B |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| `stationary_feasible` | False | `uncoordinated` | 0.0053 | 0.0000 | 177 | 119 | 0 |
| `stationary_feasible` | False | `fixed_priority` | 0.9947 | 0.9796 | 0 | 0 | 0 |
| `stationary_feasible` | False | `round_robin` | 0.9947 | 0.9800 | 0 | 0 | 432 |
| `stationary_feasible` | False | `edf_centralized` | 0.9947 | 0.9756 | 0 | 0 | 1728 |
| `stationary_feasible` | False | `proportional_shadow_local` | 0.9947 | 0.9756 | 0 | 0 | 864 |
| `stationary_feasible` | False | `token_ring_distributed` | 0.9947 | 0.9800 | 0 | 0 | 432 |
| `bursty_rare_deadline` | False | `uncoordinated` | 0.0824 | 0.0556 | 148 | 108 | 0 |
| `bursty_rare_deadline` | False | `fixed_priority` | 0.9176 | 0.7143 | 14 | 0 | 0 |
| `bursty_rare_deadline` | False | `round_robin` | 0.9824 | 0.9388 | 3 | 0 | 396 |
| `bursty_rare_deadline` | False | `edf_centralized` | 1.0000 | 1.0000 | 0 | 0 | 1600 |
| `bursty_rare_deadline` | False | `proportional_shadow_local` | 0.9059 | 0.7500 | 9 | 0 | 944 |
| `bursty_rare_deadline` | False | `token_ring_distributed` | 0.9824 | 0.9388 | 3 | 0 | 396 |
| `asymmetric_skew` | False | `uncoordinated` | 0.0111 | 0.0000 | 171 | 117 | 0 |
| `asymmetric_skew` | False | `fixed_priority` | 0.9944 | 0.9697 | 1 | 0 | 0 |
| `asymmetric_skew` | False | `round_robin` | 1.0000 | 1.0000 | 0 | 0 | 440 |
| `asymmetric_skew` | False | `edf_centralized` | 1.0000 | 1.0000 | 0 | 0 | 1760 |
| `asymmetric_skew` | False | `proportional_shadow_local` | 0.9556 | 0.9091 | 3 | 0 | 920 |
| `asymmetric_skew` | False | `token_ring_distributed` | 1.0000 | 1.0000 | 0 | 0 | 440 |
| `overloaded_infeasible` | True | `uncoordinated` | 0.0000 | 0.0000 | 381 | 120 | 0 |
| `overloaded_infeasible` | True | `fixed_priority` | 0.2963 | 0.0000 | 267 | 0 | 0 |
| `overloaded_infeasible` | True | `round_robin` | 0.2963 | 0.2857 | 262 | 0 | 480 |
| `overloaded_infeasible` | True | `edf_centralized` | 0.2963 | 0.0286 | 262 | 0 | 1920 |
| `overloaded_infeasible` | True | `proportional_shadow_local` | 0.2963 | 0.0286 | 262 | 0 | 960 |
| `overloaded_infeasible` | True | `token_ring_distributed` | 0.2963 | 0.2857 | 262 | 0 | 480 |
