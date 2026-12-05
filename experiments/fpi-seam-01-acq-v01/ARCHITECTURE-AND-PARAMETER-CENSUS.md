# Architecture and Parameter Census (`FPI-SEAM-01`)

- **Parameter Target (`CompositionalPlasticCTM M11`):** `48272` trainable parameters (`43,457` core + `4,815` `C_omega`).
- **Shared Update Bound & Optimizer:** `AdamW(lr=3e-3, weight_decay=1e-4, clip_grad=2.0)`, `300` updates x `batch_size=36`, boundaries `(2, 4, 6, 8)` outer uniform posterior CE, independent radial bounds `C_e = 12 * sqrt(dim(e))`, `C_d = 4.0`.

| Architecture | Family | Hidden Width `H` | Trainable Params | Delta vs `M11` | Active `e+d` Coeffs | `C_e` | `C_d` | Preflight `2` Fits (`CPU-s`) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| `F16` | `F` | `187` | `48459` | `+0.387%` | `104 B` | `37.9473` | `4.0` | `55.62` |
| `F0` | `F` | `201` | `48451` | `+0.371%` | `40 B` | `37.9473` | `4.0` | `54.38` |
| `J16` | `J` | `78` | `48150` | `-0.253%` | `1032 B` | `186.6762` | `4.0` | `93.75` |
| `J0` | `J` | `82` | `48294` | `+0.046%` | `968 B` | `186.6762` | `4.0` | `124.38` |
| `Matched_M11` | `PlasticCTM_M11` | `GRU64` | `48272` | `+0.000%` | `1664 B` | `P<=4` | `coupled` | `231.25` |

- **Total Projected 10-Fit CPU:** **`559.38 s`** (strictly inside `1,100 s` training budget and `1,800 s` grand cap).
