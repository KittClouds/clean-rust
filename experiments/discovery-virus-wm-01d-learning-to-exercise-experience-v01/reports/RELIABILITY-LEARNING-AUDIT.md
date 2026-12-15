# Stage D2 · Learned Witness Reliability Study (`REL0..REL5`)

- **Qualification:** `HOLD` (Exploratory research only; zero access to `DA-SELECT`)
- **Evaluation split:** 5-fold component-grouped OOF on `DA-ACQ (475)` + prospective `DA-CAL (163)`
- **Wall time:** `12.31s`

## Calibration & Discrimination Across Arms (`R_e`, `R_t`, `R_u`)

| Arm | OOF NLL `R_t` | OOF Brier `R_t` | OOF ECE `R_t` | `DA-CAL` NLL `R_t` | `DA-CAL` ECE `R_t` | Cov@0.80 | Wrong@0.80 | Coeff Bytes (f32) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `REL0_SP7_DET` | 0.7002 | 0.2167 | 0.1223 | - | - | 0.0795 | 0.0362 | 0 |
| `REL1_SCALAR` | 0.5716 | 0.1966 | 0.0149 | 0.5777 | 0.0407 | 0.2276 | 0.0973 | 48 |
| `REL2_MULTIVAR` | 0.5655 | 0.1930 | 0.0223 | 0.5584 | 0.0260 | 0.2358 | 0.0911 | 420 |
| `REL2_DAMAGE_WEIGHTED` | 0.6842 | 0.2430 | 0.2159 | 0.6995 | 0.2353 | 0.1147 | 0.0598 | 420 |
| `REL3_CONJ` | 0.5665 | 0.1932 | 0.0244 | 0.5565 | 0.0242 | 0.2387 | 0.0918 | 492 |
| `REL4_REGIME` | 0.5665 | 0.1932 | 0.0204 | 0.5571 | 0.0230 | 0.2380 | 0.0958 | 468 |
| `REL5_DEP_RECURRENCE` | 0.5663 | 0.1927 | 0.0192 | 0.5569 | 0.0304 | 0.2435 | 0.0955 | 492 |

## Downstream DD4 Consumer Impact (`L1 Write/Weight Gate`)

- `DA-ACQ` OOF: DD4 baseline `Joint F1 = 33.057%` (`d=81`, `R=111`, `L=31`, `A=50`, `F=117`) vs L1 Anchor-Gated `Joint F1 = 33.405%` (`d=72`, `R=138`, `L=26`, `A=46`, `F=137`, `delta=+0.348 pp`)
- `DA-CAL` Prospective: DD4 baseline `Joint F1 = 29.329%` (`d=23`, `CRAFT +FP=11`) vs L1 Anchor-Gated `Joint F1 = 29.256%` (`d=31`, `CRAFT +FP=10`, `delta=-0.074 pp`)
