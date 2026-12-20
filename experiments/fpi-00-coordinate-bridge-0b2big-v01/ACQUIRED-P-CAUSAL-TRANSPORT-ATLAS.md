# FPI-00 Stage 0B.2B-I-G — Acquired-P Causal Transport Atlas (`Gates 06, 08, 15`)

All `16` frozen `u300` checkpoints evaluated with zero parameter changes and full `CI-B` recomputation of `C_omega(s_end)` after zeroing `P`.

## 1. Primary (`K_M11`) & Key Controls on `Cohort_G1_79` & `Cohort_G012_41`

| Specimen (`TUNE_R` Admitted) | `G0` Acc (`CLL`) | **`G1` Acc (`CLL`)** | `G1 A2` Acc | `G1 CI-B` Acc (`CLL`) | **`G1 P` Contrib (`CIB-G1`)** | `A3` Swap Follow (`Both Exact`) | `G1 - G0` Cluster `95% CI` | `G2` Scramble (`Cohort 41`) |
|---|---:|---:|---:|---:|---:|---:|---|---|
| **`K_M11_s20261204`** (`79`) | `0.3362` (`1.1016`) | **`0.5752`** (`0.7621`) | `0.3354` | `0.3394` (`1.0986`) | **`+0.3365`** | **`0.6670`** (`0.1013`) | `+0.2668 [+0.184, +0.351]` | `0.3262` (`G1=0.6082`) |
| **`K_M11_s20261204`** (`TUNE 18`) | `0.3090` (`1.1059`) | **`0.6042`** (`0.7815`) | `0.3333` | `0.3160` (`1.0972`) | **`+0.3158`** | — | **`+0.2991 [+0.121, +0.478]`** | — |
| **`K_M11_s20261205`** (`79`) | `0.3323` (`1.1156`) | **`0.5696`** (`0.7897`) | `0.3608` | `0.3259` (`1.0979`) | **`+0.3082`** | **`0.5232`** (`0.0000`) | `+0.2407 [+0.161, +0.313]` | `0.3582` (`G1=0.5671`) |
| **`K_M11_s20261205`** (`TUNE 18`) | `0.3403` (`1.1210`) | **`0.5868`** (`0.7693`) | `0.3299` | `0.3021` (`1.0965`) | **`+0.3272`** | — | **`+0.2545 [+0.083, +0.426]`** | — |
| `K_M10_s20261204` (`79`) | `0.3291` | `0.3797` | — | `0.3228` | `+0.0254` | — | — | — |
| `K_M10_s20261205` (`79`) | `0.3283` | `0.3386` | — | `0.3299` | `+0.0014` | — | — | — |
| `K_M01_s20261204` (`79`) | `0.3347` | `0.4122` | — | `0.3259` | `+0.0494` | — | — | — |
| `K_M01_s20261205` (`79`) | `0.3410` | `0.3972` | — | `0.3410` | `+0.0286` | — | — | — |
| `K_M00` (`2` seeds, `79`) | `0.335 / 0.321` | `0.351 / 0.375` | — | `0.350 / 0.357` | `+0.002 / +0.002` | — | — | — |
| `R_*` (All `8` controls, `79`) | `0.324–0.344` | `0.327–0.368` | — | `0.306–0.350` | `-0.0002..+0.0013` | — | — | — |

## 2. Double Dissociation & Geometric Mechanism Verification

- **Scramble vs Canonical Control (`Cohort_G012_41`, `41` eps / `656 q` / `14` clusters):** `G2_scramble` gains zero (`-0.0153 [-0.083, +0.053]` & `+0.0361 [-0.013, +0.093]` vs `G0`), while `G1 - G2` hits **`+0.3211 [+0.201, +0.452]`** (`CLL -0.4661`) & **`+0.1871 [+0.106, +0.273]`** (`CLL -0.2694`), confirming canonical alignment specifically unlocks frozen `K_M11`.
- **Acquired `P` Causality (`CI-B`):** Removing `P` after support completely erases transformed coordinate acquisition in `K_M11` (`joint_omega_x`: `0.3797 -> 0.0000`, `0.3418 -> 0.0000`; `P_cll = +0.3365 / +0.3082` nats), while `R_*` frozen controls gain nothing under `G1`.
- **Metamorphic parity:** `0.0` float difference between adapter-transformed tensors and literal canonicalized episodes across all `16` checkpoints (`< 1e-6`).
