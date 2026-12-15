# Preservation Horizon Atlas (`Gates 18–19`: `H ∈ {0, 1, 3, 8, 16, 32}`)

All `8` models (`4 F16` + `4 F0`) were stressed after an `8`-step rank-`4` prefix across horizons `H ∈ {0, 1, 3, 8, 16, 32}` under four regimes: `distinct_redundant`, `repeated_fresh_id`, `duplicate_seq_id` (validator-gated), and `frozen_no_step`. Notice `C -> I flips` counts individual queries out of `108 x 16 = 1,728` pairs that flipped from correct at `H_0` to incorrect.

## 1. Horizon Decay Under `distinct_redundant` & `repeated_fresh_id`

| Specimen | Stress Regime | `H_0` Acc | `H_1` Acc (`C->I`) | `H_3` Acc (`C->I`) | `H_8` Acc (`C->I`) | `H_16` Acc (`C->I`) | `H_32` Acc (`C->I`) | `e` / `d` Clips | Practical `H3` / `H32` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| `F-KP_s20261204` | `distinct_redundant` | `0.992` | `0.987 (9)` | `0.923 (119)` | `0.576 (718)` | `0.303 (1190)` | **`0.334 (1137)`** | `3403 / 3456` | `False / False` |
| `F-KP_s20261205` | `distinct_redundant` | `1.000` | `0.991 (16)` | `0.929 (123)` | `0.534 (806)` | `0.359 (1108)` | **`0.363 (1101)`** | `3369 / 3456` | `False / False` |
| `F0-KP_s20261204` | `distinct_redundant` | `0.921` | `0.892 (59)` | `0.836 (171)` | `0.539 (693)` | `0.397 (978)` | **`0.394 (962)`** | `3336 / 0` | `False / False` |
| `F0-KP_s20261205` | `distinct_redundant` | `0.995` | `0.986 (16)` | `0.958 (64)` | `0.469 (909)` | `0.359 (1104)` | **`0.333 (1149)`** | `3420 / 0` | `False / False` |
| `F-P_s20261204` | `distinct_redundant` | `0.898` | `0.892 (22)` | `0.862 (88)` | `0.751 (292)` | `0.659 (454)` | `0.461 (784)` | `698 / 2396` | `False / False` |
| `F-P_s20261205` | `distinct_redundant` | `0.924` | `0.911 (25)` | `0.859 (117)` | `0.757 (305)` | `0.680 (453)` | `0.587 (611)` | `544 / 3268` | `False / False` |
| `F0-P_s20261204` | `distinct_redundant` | `0.979` | `0.972 (13)` | `0.957 (38)` | `0.901 (134)` | `0.796 (315)` | `0.557 (731)` | `528 / 0` | `False / False` |
| `F0-P_s20261205` | `distinct_redundant` | `0.878` | `0.870 (23)` | `0.849 (56)` | `0.828 (124)` | `0.723 (315)` | `0.562 (585)` | `438 / 0` | `False / False` |
| `F-KP_s20261204` | `repeated_fresh_id` | `0.992` | `0.982 (17)` | `0.926 (114)` | `0.504 (843)` | `0.377 (1062)` | **`0.367 (1080)`** | `3415 / 3456` | `False / False` |
| `F-P_s20261204` | `repeated_fresh_id` | `0.898` | **`0.605 (515)`** | `0.366 (939)` | `0.332 (1034)` | `0.326 (1045)` | **`0.324 (1024)`** | `2481 / 3456` | `False / False` |
| `F0-KP_s20261205` | `repeated_fresh_id` | `0.995` | `0.977 (32)` | `0.840 (269)` | `0.415 (1006)` | `0.345 (1128)` | **`0.319 (1173)`** | `3439 / 0` | `False / False` |
| `F0-P_s20261204` | `repeated_fresh_id` | `0.979` | **`0.502 (831)`** | `0.388 (1024)` | `0.352 (1095)` | `0.337 (1119)` | **`0.326 (1138)`** | `3043 / 0` | `False / False` |

## 2. Guarded Controls (`duplicate_seq_id` & `frozen_no_step`)

Across **all `8` specimens**, both `duplicate_seq_id` (validator admits event `1` once and skips duplicates) and `frozen_no_step` achieve **`0` `C->I` flips, `0.000` max intermediate accuracy drop, `0.000` CLL rise, `0` clip hits, and `passes_H3 = passes_H32 = True`** across `H = 0..32` (`validator_bytes = 192` constant).

## 3. Physical Mechanism of Preservation Failure

1. **Every unguarded continuous `U_\theta` collapses by `H = 32` (`first_c_to_i_step = 1` on all `8/8` specimens):** On `F-KP` and `F0-KP`, aggressive step norms (`||e||` driven into the `12.0` hard sphere, `3,336–3,439` clip hits) wash out stored geometry to random guessing (`0.319–0.394`) by `H = 16–32`.
2. **Why `P`-only arms decay slower on `distinct_redundant` yet crash at `H = 1` on `repeated_fresh_id`:** `F-P` and `F0-P` use gentler gain (`438–698` `e` clips over `32` diverse events), retaining `0.461–0.587` at `H = 32` on distinct points, yet a *single* duplicate observation (`H = 1`) drops `F-P_s20261204` from `0.898 -> 0.605` (`515` flips) and `F0-P_s20261204` from `0.979 -> 0.502` (`831` flips).
3. **Implication for `SEAM-03`:** Bounded neural states without a discrete/projected belief-preservation invariant cannot distinguish redundant evidence from novel drift over long streams.
