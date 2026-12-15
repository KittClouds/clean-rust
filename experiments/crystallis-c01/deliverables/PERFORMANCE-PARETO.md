# CRYSTALLIS C01 · Matched Quality-Adjusted Performance Pareto

**Measurement Labels:** All latencies, VRAM deltas, and device attributes are **measured** (CUDA events / `Wall-clock` / Win32 / `cudaMemGetInfo`). FLOPs and TFLOP/s are **calculated** from exact token counts (`SQ=14`, `Q32=496`, `DOCS_24=2,574`, dense work `F = 2 * M * 113,246,208`). Hardware counters (achieved occupancy, L2 hit rate, bank conflicts) are **unavailable** in this environment and never claimed.

## 1. GPU Pareto Frontier (RTX 3080 12 GiB, `C6B`, CUDA Graphs)

| Arm | Representation Lifetime | VRAM Delta (MiB) | Load (ms) | SQ 14t (ms) | Q32 496t p50 (ms) | Q32 p95 (ms) | Q32 tok/s | D24 2,574t (ms) | D24 tok/s | Min Cos vs FP16 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `G0 Sovereign FP16` | Persistent FP16 (`cublasGemmEx`) | `~420+` | `1,605.8` | `0.991` | `4.222` | — | `117,480` | `28.826` | `89,294` | `1.00000` |
| `G1 C00 SIMT Host` | Persistent SoA Q4 (SIMT LUT) | `196.0` | `1,482.4` | `2.262` | `48.804` | `51.408` | `10,163` | `253.650` | `10,148` | `0.97236` |
| `G2 Recon FP16 Host` | Persistent Decoded FP16 (`cublas`) | `392.0` | `552.9` | `0.908` | `4.309` | `4.602` | `115,105` | `31.450` | `81,843` | `0.97243` |
| `G2b Baked FP16 Host` | Persistent `W_q R` (`cublas`, no FWHT) | `392.0` | `1,490.4` | `0.883` | `4.314` | `5.498` | `114,969` | `30.594` | `84,133` | `0.97243` |
| **`G3 ProjLocal Host`** | **Proj-Local Decode (`+18 MiB`) + `cublas`** | **`214.0`** | `339.0` | `1.210` | **`4.166`** | `4.535` | **`119,062`** | **`28.398`** | **`90,639`** | `0.97243` |
| **`G5 Tensor Crystal Host`** | **Persistent Frag Q4 + Tile MMA** | **`196.0`** | **`323.3`** | `0.996` | **`4.920`** | `5.738` | `100,811` | `31.871` | `80,763` | **`0.97233`** |
| **`G5 Tensor Crystal Dev`** | **Persistent Frag Q4 + Dev Embed** | `384.0` | `359.1` | **`0.959`** | **`4.558`** | `5.051` | **`108,822`** | `30.662` | `83,948` | **`0.97233`** |

- **Camp 01 Attribution Conclusion (`AC-H01`):** `95.5%` of `G1`'s `49.62 ms` ungraphed `Q32` latency (`47.37 ms` of `49.62 ms`) came strictly from `crystallis_q4_soa_gemm_f16` SIMT LUT projections; switching those same frozen Q4 matrices to `G5` tile-local Tensor Core MMA drops projection time **`12.8×`** (`47.365 ms -> 3.694 ms` ungraphed) and end-to-end `Q32` **`9.9×`** (`48.804 ms -> 4.920 ms` graphed, **`10.7×` with device embed `4.558 ms`**), surpassing both C01's `<= 10 ms` target and `6–8 ms` stretch target at **zero VRAM increase (`196.0 MiB`)**!
- **FWHT Attribution (`G2` vs `G2b`):** All 24 runtime `FWHT-256` calls (`fwht_o + fwht_down`) consume only **`0.586 ms`** total on `Q32`.

## 2. CPU Pareto Frontier (Ryzen 7 5800X3D, `8` physical cores, `55.76 MiB` trunk)

| Arm | Representation / Lifetime | SQ 14t (ms) | Q32 496t (ms) | D24 2,574t (ms) | D24 tok/s | Min Cos vs FP16 | Min Cos vs `P1` |
|---|---|---:|---:|---:|---:|---:|---:|
| `P0 ORT Q4F16` | Incumbent ORT `MatMulNBits` | `25.19` | — | `4,242.95` | `606.7` | — | — |
| `P1 C00 Avx2Int8Shuffle` | Packed i8 (`M4×N1`, per-call alloc) | **`22.60`** | `523.95` | `3,170.81` | `811.8` | `0.97221` | `1.000000` |
| `P2 Audited I8` | Audited finite-safe i8 (`M4×N1`, zero alloc) | `24.71` | `577.97` | `3,344.59` | `769.6` | `0.97221` | `1.000000` |
| **`P3 I8 M4×N2`** | **Packed i8 `4×2` register tile (compact)** | `24.21` | `551.89` | **`3,063.99`** | **`840.1`** | `0.97221` | `1.000000` |
| `P3 I8 M2×N4` | Packed i8 `2×4` register tile | `26.20` | `578.13` | `3,218.58` | `799.7` | `0.97221` | `1.000000` |
| `P3 I8 M8×N1` | Packed i8 `8×1` register tile | `27.11` | `567.63` | `3,210.06` | `801.9` | `0.97221` | `1.000000` |
| **`P5 ProjLocal F32`** | **Proj-local F32 decode (`<= 18 MiB`) + SGEMM** | `34.31` | **`510.04`** | **`2,748.96`** | **`936.4`** | **`0.97239`** | `0.999731` |
| `P4 TileF32 M4×N2` | Tile-local F32 `vpermps` LUT `4×2` | `61.36` | `1,046.34` | `5,755.30` | `447.2` | `0.97239` | `0.999731` |
| `P6 PairActLut` *(neg)* | `128×256` pair-product LUT | `618.23` | `23,954.65` | `124,700.12` | `20.6` | `0.97239` | `0.999731` |

- **Crossover (`AC-H04`, `AC-H06`):** `P5_proj_local_f32` loses at `SQ (14t)` (`34.31 ms` vs `22.60 ms`) because decoding a projection `[N, K]` exceeds `14` rows of reuse, **but wins decisively at `Q32 (510.04 ms)` and `DOCS_24` (`936.4 tok/s`, `+54.3%` over ORT Q4F16 `606.7 tok/s`)**! Neither CPU arm hits the aspirational `<= 20 ms` SQ / `>= 1,000 tok/s` D24 stretch targets without full offline INT8/F32 weight repacking or AMX/AVX-512.

## 3. Coexistence & Selection Frontier (`AC-H08`)

- **Bidirectional CPU + GPU `G5`:** CPU `4`-doc latency = `680.8 -> 678.8 ms` (`0.997×`, zero slowdown) while GPU `G5` runs continuously without CPU interference (`206.9 batch/s` sustained vs `99.2` isolated unthrottled warm-start measurement).
- **CPU Embed + CPU 5,040-Span Retrieval:** Embed `680.8 -> 695.5 ms` (`1.022×`), Retrieval `p50 = 3.38 -> 3.55 ms`, `p95 = 3.52 -> 5.19 ms`.
- **Policy:** `free_vram < 220 MiB` or GPU busy -> **C01 CPU** (`P3_i8_m4n2` for `M <= 32`, `P5_proj_local_f32` for `M > 32`); `220 <= free_vram < 450 MiB` -> **C01 GPU `G5` HostPinned** (`196 MiB`, `4.92 ms` Q32, `323 ms` load) or **`G3`** (`214 MiB`, `4.17 ms` Q32); uncontended bulk -> **Sovereign FP16** (`4.22 ms` Q32) or **`G5_dev`** (`4.56 ms` Q32).
