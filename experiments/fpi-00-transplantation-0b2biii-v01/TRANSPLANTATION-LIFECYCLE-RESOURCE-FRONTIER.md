# FPI-00 Stage 0B.2B-III-T0 — Transplantation Lifecycle Resource Frontier (`Gate 10`, FIREFLY XVI)

Evaluated on `Pair_G_Incompat` (`54` donor/recipient pairs, `864` queries) alongside ordinary exact `GF(3)` Gauss-Jordan solving ([T0-T5-MATCHED-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/fpi-00-transplantation-0b2biii-v01/T0-T5-MATCHED-RESULTS.json), [RESOURCE-LEDGER.jsonl](file:///c:/code%20land/clean-rust/experiments/fpi-00-transplantation-0b2biii-v01/RESOURCE-LEDGER.jsonl)).

## 1. Stage-Separated Compute & Memory Economics (`54` Pairs)

| Stage / Incumbent | Raw Transfer Payload / Pair | Metadata + Adapter Buffer | Resident Decoder / Model State | Measured CPU (`54` pairs) | Acc (`s20261204`) |
|---|---:|---|---|---:|---|
| **`Exact GF(3)` Gauss-Jordan (`G0` raw)** | `<= 30 B` RREF | `0 B` frame (streaming incremental) | Tiny finite-field RREF solver | `0.015625 s` | **`1.0000` (`0.0` CLL)** |
| **1. `G1` Public Frame Selection** | `—` | `36 B` frame + `8×4` temp operand buffer | Public geometry only (`0` labels) | `0.015625 s` | `—` |
| **2. Independent Donor Support Acq + Snap** | `—` | `36 B` frame | `48,272` params (`193,088 B`) + `416` active / `672` alloc floats (`1,664 / 2,688 B`) | `0.0625 s` | `0.5405` (`PK` `0.6250`) |
| **3. Serialize + Reset (`h=0,M=0,-1`) + Install `R-P`** | **`1,024 B`** (`P_ctx0`) | `36 B` frame | Same `1,664 / 2,688 B` clean recipient state | `< 0.005 s` | `—` |
| **4. Transplanted `R-P` Query Exec (`T3`)** | **`1,024 B`** (`P_ctx0`) | `36 B` frame | Frozen `C_omega` (`4,815` params = `19,260 B`) + `conv3` | `< 0.005 s` | `PK` dis `0.6405`, `PG` `0.5574` |
| **5. Compact `R-Soft` Serialized Exec** | **`60 B`** (`5×3` FP32) | `36 B` frame | **`0 B` neural weights** (isolated `conv3`) | `< 0.005 s` | Bit-exact **`0.0` diff** vs `T3` |
| **6. Recipient Original `P` Restoration** | `1,024 B` (`P_recip`) | `36 B` frame | Clean reset -> reinstall `P_recip` | `< 0.005 s` | **`0.0` diff** vs `T0` |

## 2. Budget & Watchdog Summary (`Gate 17`: `PASS`)

- **Distinction:** Experimental neural function acquisition (`~0.063 s / 54` + `193,088 B` checkpoint) is strictly costlier and less accurate than exact `GF(3)` elimination (`0.0156 s`, `<= 30 B`, `1.0000` acc). `R-Soft` (`60 B`) executes cheaply *after* neural acquisition and `C_omega` decoding (`0.0` parity loss), while `R-P` (`1,024 B`) is the actual neural plastic state transplanted across runtimes.
- **Stage Totals:** **`10.25 / 300.0 CPU-s`** (`289.75 s` unused; includes `0.5 s` pre-check billing + `0.2344 s` Gates 00–02 + `9.5156 s` Gates 03–10), `max_inc_rss = 16.3047 MiB <= 2,048 MiB`, **`min_avail_ram = 8,302.60 MiB >= 2,048 MiB`** across `16` `0.25 s` periodic + boundary checks.
