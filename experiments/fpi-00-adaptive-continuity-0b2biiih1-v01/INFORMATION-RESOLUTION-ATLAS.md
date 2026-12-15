# Information Resolution Atlas (`Gates 05–07`)

**Population Lock JSON:** [`CONTINUATION-POPULATION-LOCK.json`](file:///c:/code%20land/clean-rust/experiments/fpi-00-adaptive-continuity-0b2biiih1-v01/CONTINUATION-POPULATION-LOCK.json)  
**GF(3) Incumbent Benchmarks:** `Pop_K`: `1.0000` resolving acc, `0.0` regret, `0.28125 CPU-s`; `Pop_G`: `1.0000` acc, `0.0` regret, `0.0625 CPU-s` (`30 B` RREF).

## 1. Exact GF(3) Posterior Schedule Across Prefix & Continuation Boundaries

| Stage | Support Points | GF(3) Rank | Compatible $|\Omega_t| = 3^{5-r}$ | 81-Domain Determined / Unresolved | Primary 16-Query Bank Split |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Prefix (`H0`)** | `{0, e_i, e_j, e_k}` (4 obs, omitted `e_m` counterbalanced) | `4` | `3` | `27 / 54` | `8` determined (`x_m=0`) + `8` unresolved (`x_m!=0`) |
| **Resolving (`t=4..7`)** | First event `e_m` (`rank -> 5`), +3 distinct lawful | **`5`** (`at t=4`) | **`1`** | **`81 / 0`** | All `16 / 16` determined (`+8` newly resolved) |
| **Redundant (`t=4..7`)** | 4 distinct lawful points inside `{x_m == 0}` plane | **`4`** (unchanged) | **`3`** | **`27 / 54`** (unchanged) | Exact same `8` determined + `8` unresolved |

## 2. Achieved Authorized Populations (`DEV_TUNE` Only, `54 DEV_CONFIRM` Sealed)

- **`Pop_K_Canon_216`:** `27` `DEV_TUNE` rules $\times$ `8` histories (`54` per missing coordinate `0..3`).
- **`Pop_G_Coord_85`:** `648` candidate geometries (`27 x 24`) screened -> **`85` strict `DEV_TUNE -> DEV_TUNE`** admitted (`27` orig / `26` trans rules, `23/20/24/18` missing coords). Discloses explicitly per Section 9.5 that its fixed `G1` frame derives from pre-agreed public resolving basis points (`0` labels) held identical across Resolving & Redundant.
- **`Pop_Arb_Rank4_54` (Diagnostic, Section 9.6):** `54` coupled `(w_2, w_3)` histories reported strictly separately.
