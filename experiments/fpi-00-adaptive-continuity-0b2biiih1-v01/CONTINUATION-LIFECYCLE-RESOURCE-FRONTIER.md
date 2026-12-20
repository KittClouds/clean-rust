# Continuation Lifecycle Resource Frontier (`Gate 19`)

**Ledger:** [`RESOURCE-LEDGER.jsonl`](file:///c:/code%20land/clean-rust/experiments/fpi-00-adaptive-continuity-0b2biiih1-v01/RESOURCE-LEDGER.jsonl) | **Hard Ceiling:** `600.0 CPU-s` (`CUDA=-1`, `threads=2`, `BelowNormal`)

| Phase | Phase Wall (s) | Billed Cum CPU (s) | Min Avail RAM (MiB) | Peak Inc RSS (MiB) | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `Gate 00` Reconciliation | `0.1901` | `0.2188` | `10,444.38` | `92.03` | `PASS` |
| `Gates 01–04` (Initial default BLAS run billed) | `9.1114` | `54.4063` | `—` | `—` | `BILLED_RERUN` |
| `Gates 01–04` (OpenBLAS=2 run) | `20.7668` | `188.5938` | `9,751.45` | `143.86` | `PASS` |
| `Gates 05–07` Populations & GF(3) Ref | `1.8326` | `190.2344` | `9,280.51` | `16.37` | `PASS` |
| `Gates 08–12` Same-Ckpt (All 8 arms x 2) | `24.6438` | `227.7500` | `8,953.79` | `84.91` | `PASS` |
| `Gates 13–19` Cross-Seed (All 11+2 arms x 2) | `37.1182` | `272.0625` | `8,317.13` | `159.37` | `PASS` |
| `Gate 20` Verifier & `10/10` Defects | `0.3827` | **`273.8906`** (`45.65%`) | `9,071.82` | `70.88` | **`PASS`** |

## Full Machinery vs Exact Incremental GF(3) Incumbent

- **Exact Incremental `GF(3)` RREF:** `30 B` persistent state, **`0.28125 CPU-s`** (`216` eps `Pop_K`) & **`0.0625 CPU-s`** (`85` eps `Pop_G`), **`1.0000` resolving acc, `0.0` regret**.
- **Neural Continuation Lifecycle (`H01 / X01 / X02`):** Requires `193,088 B` frozen `K_M11` core (`19,260 B` `C_omega` + `~174 kB` support/plastic update machinery), `1,024 B` `P`, plus (`X01`/`X02`) `10,280 B` donor reader `(A_D, c_D)` and (`X02`) `2,048 B` orthogonal gauge maps. No finite economic break-even vs exact `GF(3)` RREF.
