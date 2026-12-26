# ABLATION RESULTS (`REC-03`, `REC-08`, `REC-09`)

## Physical Transport & Anatomical Interventions (Live `SOMA PRIMA`)

| Intervention | Target | Result (`H1_SYNERGIA`, out of 256) |
| --- | --- | --- |
| Baseline live `COOP` | `TileChip` wire `0 -> 1` | **255 / 256** |
| `tw2_sever(0, 1)` | Wire removal + DRC recompile | **135 / 256** (collapses to chance) |
| `tw2_ablate_organ(0)` | Sender quiesce + `active_mask` clear | **135 / 256** |
| In-transit payload sign flip | `wp.payload[0] = -wp.payload[0]` + re-seal | **`100%`** decoded `got_x` flipped |
| In-transit CRC tamper | Byte mutation without re-seal | **`384 / 384` dropped** |
| `tw2_set_delay(0, 1, 1)` | 1-tick pipeline delay (`x_{t-1}`) | **137 / 256** |
| `apply_feedback = false` | No post-prediction consequence feedback | **113 / 256** |
| `PF-09` inactive isolation | Zero writes to unexecuted organ/cols | **Verified exact** |

## Policy & State Interventions (`N1`, `L=8`)

- `S1_SELF_REPLAY`: **bit-exact** `S0` match (`R1_H5`, `N1_H5`, `N1_H7`).
- `S3_STATIC_TIME_ID`: **matches `S0` identically** (`361,114` on `H5`, `340,149` on `H7`).
- `S4_V6_STATIC_SCHED`: **improves** `V6` (`+8,854` on `H5`, `+12,659` on `H7`).
- `T10_SHAM`: **bit-exact** `T0` match on both `R1` and `N1`.
- `T3_UTIL_ONLY`: **`0.0000`** transfer across every metric.
- `T2_VISC_ONLY`: **`1.1134`** probe count, **`0.4681`** net utility transfer.
- `D_DISC_REL_SHUFFLE`: `dev_tauB=469`, `dev_tauCOOP=400`, `unshuf=163,232` vs `shuf=163,247` (`+15`).
