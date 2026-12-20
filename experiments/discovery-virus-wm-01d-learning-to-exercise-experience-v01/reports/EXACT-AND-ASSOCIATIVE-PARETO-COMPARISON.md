# Stage D7 · Exact (`DD4`/`DD3`) vs Associative (`AM3 D=128 F32`) vs Learned (`WM-01D`) Pareto

| Policy / Substrate | `DA-SELECT` Exact F1% | `DA-SELECT` Joint F1% | Net TP | Damage `D` | `CRAFT +FP` | Utility `(lam=2)` | Read Postings |
|---|---:|---:|---:|---:|---:|---:|---:|
| `DA_SELECT_FROZEN_BASE_E3` | 43.250 | 34.605 | +0 | 0 | 0 | 0 | 0 |
| `DA_SELECT_DD4_SP7_OFF` | 43.250 | 35.414 | +25 | 15 | 2 | 5 | 4556 |
| `DA_SELECT_DD4_SP7_CAU` | 43.250 | 34.905 | +9 | 10 | 0 | -1 | 2346 |
| `DA_SELECT_DD3_CAP3` | 43.250 | 35.390 | +25 | 24 | 2 | -11 | 11887 |
| `DA_SELECT_AM3_D128_F32` | 43.250 | 35.208 | +20 | 32 | 2 | -22 | 0 |
| `DA_SELECT_WM01D_FROZEN_OFF` | 43.250 | 35.292 | +20 | 4 | 0 | 16 | 2360 |
| `DA_SELECT_WM01D_FROZEN_CAU` | 43.250 | 34.877 | +8 | 2 | 0 | 6 | 1193 |
| `DA_SELECT_WM01D_FULL_MOD_OFF` | 43.250 | 34.537 | -2 | 74 | 0 | -76 | 1486 |
| `DA_SELECT_CI_UNIFIED_KM` | 43.250 | 36.448 | +84 | 200 | 24 | -262 | 0 |
