# FPI-00 Stage 0B.2B-II-S — Separation Lifecycle Resource Frontier (`Gate 11`, FIREFLY XVI Accounting)

Evaluated on **`Population G` (`Cohort_G1_79`: `79` eps, `1,264` queries)** alongside `Population K` (`108` eps), separating stage costs and raw vs complete implementation byte footprints ([STATE-SEPARATION-FACTORIAL-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-functional-separation-0b2biis-v01/STATE-SEPARATION-FACTORIAL-RESULTS.json), [RESOURCE-LEDGER.jsonl](file:///c:/code%20land/clean-rust/experiments/fpi-00-functional-separation-0b2biis-v01/RESOURCE-LEDGER.jsonl)).

## 1. Stage-Separated Compute & Complete Payload Frontier (`79` Episodes)

| Engine / Stage | Raw Exported Payload / Ep | Metadata + Adapter Buffer / Ep | Resident Decoder & Mutable Tensors | Measured CPU (`79` eps) | `Acc / CLL` (`s20261204`) |
|---|---:|---|---|---:|---|
| **`Exact GF(3)` (`G0` raw ordinary solver)** | `<= 30 B` RREF | `0 B` frame (streaming incremental) | Tiny finite-field RREF solver | `0.046875 s` | **`1.0000 / 0.0000`** |
| **Stage 1: `G1` Public Frame Selection** | `—` | `36 B` persistent frame + `8×4` raw int buffer | Public geometry only (`0` labels) | `0.015625 s` | `—` |
| **Stage 2: Support Acquisition + Snapshot** | `—` | `36 B` frame | `48,272` params (`193,088 B`) + `416` active / `672` alloc floats (`1,664 B / 2,688 B`) | `0.078125 s` | Native `0.5752 / 0.7621` |
| **Stage 3: Clean `P-only` Separation (`R-P`)** | **`1,024 B`** (`P_ctx0`) | `36 B` frame + clean reset (`h=0,M=0,-1`) | **`C_omega`: `4,815` params (`19,260 B`)** + `conv3` | `< 0.01 s` (`0.0 s` res.) | **`0.5791 / 0.7621`** (`G-Novel 0.6146`) |
| **Stage 4: `R-Soft` (`omega_probs` Packet)** | **`60 B`** (`5×3` FP32) | `36 B` frame | **`0 B` NN weights** (isolated `conv3` only) | `< 0.01 s` (`0.0 s` res.) | **`0.5791 / 0.7621`** (`0.0` parity diff) |
| **Stage 5: `R-Hard` (`omega_hat` Modal Packet)** | **`5 B`** (`5` ternary ints) | `36 B` frame | **`0 B` NN weights** (`eval_affine` / one-hot `conv3`) | `< 0.01 s` (`0.0 s` res.) | `0.5744 / 11.7607` (CLL spike!) |

## 2. Lifecycle & Resource Accounting (`Gate 17` Compliance: `PASS`)

- **Economic Relationship to Exact Solver:** Learned `P` (`1,024 B` payload + `19,260 B` `C_omega` + `173,828 B` `core` for acquisition) is **strictly more expensive and less accurate (`0.575–0.634` vs `1.0000`)** than exact streaming `GF(3)` Gauss-Jordan (`<= 30 B`, `0.047 s`). Its scientific value is **mechanistic evidence of isolable learned fast-weight computation**, not arithmetic replacement.
- **Total Stage Execution (`PASS`):** **`19.2188 / 300.0 CPU-s`** (including **`2.0 s`** billed failed dev attempts; `280.7812 s` unused), `max_inc_rss = 28.707 MiB`, **`min_avail_ram = 8,599.54 MiB >= 2,048 MiB`** across `23` `0.25 s` periodic + boundary watchdog checks (`compliant = true`).
