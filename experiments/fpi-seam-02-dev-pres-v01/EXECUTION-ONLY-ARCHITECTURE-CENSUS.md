# Execution-Only (`F0`) vs Developmental (`F16`) Architecture Census (`Gates 03 & 04`)

| Architecture | Family | Hidden Width `H` | Trainable Params | Execution Coeffs (`e`) | Developmental Coeffs (`d`) | Total Coeffs | Pre-Eval `4`-Fit Projection (`CPU-s`) |
|---|---|---:|---:|---:|---:|---:|---:|
| `F16` (Frozen `SEAM-01R`) | `F` | `187` | `48459` | `10` (`40 B`) | `16` (`64 B`) | `104 B` | Frozen (`0` new fits) |
| **`F0` (SEAM-02 `d=0`)** | `F` | `201` | `48451` | `10` (`40 B`) | `0` (`0 B`) | `40 B` | **`155.0 s` (`<= 360 s`)** |

- *Disclosure:* `F0` (`H=201`) and `F16` (`H=187`) have different parameter shapes and distinct initializations; matching covers training opportunity, `AdamW(lr=3e-3, wd=1e-4, clip=2.0)`, `600` updates × `batch=36`, exact `L = L_qry + 0.2 * L_public_marg`, and `DEV_TRAIN` schedules.
