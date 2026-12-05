# Computational Portability Atlas

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`  
**Qualification:** `HOLD`  
**Disposition JSON:** [`CAMP-III-PORTABILITY-DISPOSITION.json`](file:///c:/code%20land/clean-rust/experiments/fpi-00-portability-atlas-0b2biii-v02/CAMP-III-PORTABILITY-DISPOSITION.json)

## 1. Multidimensional Responsibility Matrix (Section 25)

| Arm | Class | Acq Fidelity | Coord Compat | Op Compat | Reader Compat | Exec Fidelity (`Pop_C_Gn`) | Dir Spec (`PK_Inc`) | Reach & Norm (`Cov`) | State Cycle (`D->R->D`) | Economic Cost | Adaptive Cont (`H1`) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `G00_Empty` | `P0` | N/A | N/A | Fail | N/A (`0`) | Chance (`0.348 / 0.352`) | `0.000` | `100%` | Trivial | `0 B` | Untested |
| `G01_Raw_Donor_P` | `P0` | Donor (`0.607/0.543`) | Fail (`Gram 0.71/0.70`) | Fail (`0.91–0.96`) | Fail (`1.48 / 1.35`) | Chance (`0.321 / 0.327`) | `-0.001 / +0.001` | `100%` | `0.0` | `1,024 B` | Untested |
| `G02_Signed_Perm` | `P0` | Donor | Weak (`0.61/0.31`) | Fail (`0.53`) | Fail (`1.45 / 1.32`) | Weak (`0.323 / 0.397`) | `+0.028 / +0.031` | `100%` | `0.0` | `1,024 + maps` | Untested |
| `G05_Orth_Gauge_Both` | `P0` | Donor | Partial (`0.35 / 0.20`) | Fail (`0.48–0.52 > 0.10`) | Fail (`1.38 / 1.25`) | Partial (`0.415 / 0.415`) | `+0.083 / +0.053` | `100%` | **`0.0`** | `+2,048 B`, `3.67 s` | Untested |
| `G06_Matrix_ALS` | `P0` | Donor | Partial (`P_chk 0.33/0.32`) | Fail (`0.50–0.52`) | Fail (`1.36 / 1.24`) | Partial (`0.431 / 0.404`) | `+0.078 / +0.048` | `100%` | Reversible | `+2,048 B` | Untested |
| `G07_Nonorth_GL` | Rej | Donor | Ill-cond (`3.5M / 6.4M`) | Blocked | Blocked | Blocked (`0%` eval) | Blocked | **`0%` (Rejected)** | Blocked | Rejected | Untested |
| `G08_Vec_Ridge` | `P0` | Donor | `P_chk 0.16` (`eff_r 27`) | Fail (`0.63–0.69`) | Blowup (`15.8 / 13.4`) | Partial (`0.421 / 0.433`) | `+0.079 / +0.060` | `96.6%–100%` | Lossy | `263,168 B` | Untested |
| **`G09_Reader_Bridge`** | **`P2`** | Donor | N/A | **Fail (`1.04–1.07`)** | **EXACT (`<= 1.3e-14`)** | **EXACT (`0.607 / 0.529`, `0–0.008 TV`)** | **`+0.286 / +0.211`** | **`100% / 97.8%`** | Discards `null` (`2.42–2.54`) | `1,024 + 10,280 B`, `0s` | Untested |
| **`G10_Hybrid_Bridge`** | **`P2`** | Donor | Retains `91–93%` null | Projected | **EXACT (`<= 3.0e-7`)** | **EXACT (`0.607 / 0.529`)** | **`+0.286 / +0.211`** | **`100% / 97.8%`** | Retains null inside `R_N` | `+2,048 B` maps | Untested |
| `G13_Portable_Soft` | **`P2`** | Donor | Bypassed | Bypassed | Direct beliefs | **`0.611 / 0.549`** | **`+0.306 / +0.225`** | **`100%`** | Direct `60 B` | **`60 + 36 B`** | None |
| `Exact GF(3)` | Incumb | Exact | Exact | Exact | Exact | **`1.0000`** | `+1.0` ideal | `100%` | Exact | **`30 B`, `0.078 s`** | N/A |

## 2. Core Synthesis

No tested arm reaches **Class P3 (Cross-host operator portability)**. Yet **Class P2 (Cross-host execution portability)** succeeds cleanly via **`G09_Reader_Bridge`**, **`G10_Hybrid_Bridge`**, and **`G13_Portable_Soft`**, revealing a sharp mathematical separation between *functional execution equivalence* (`10`-dim reader row space) and *internal operator/plastic equivalence* (`256`-dim bilinear dynamics).
