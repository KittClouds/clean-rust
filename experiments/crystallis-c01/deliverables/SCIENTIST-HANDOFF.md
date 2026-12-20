# CRYSTALLIS C01 · Independent Scientist Handoff Package

**Campaign:** `crystallis-c01-arithmetic-crystal-v01`
**Qualification:** **`HOLD`** (experimental research complete; zero production replacement, zero model downloads, zero training, zero ORRÆA index mutation; no untouched local relevance corpus available for final non-inferiority certification).

---

## Executive Summary: Answers to the 14 Scientific Exit Questions (§36)

1. **What actually causes the C00 packed GPU throughput deficit?**
   **`95.5%` of `G1`'s latency is strictly the SIMT scalar-LUT GEMM (`crystallis_q4_soa_gemm_f16`).** In stage-by-stage CUDA event attribution on `Q32 (496 rows)`, `G1_simt_host` spent `47.365 ms` out of `49.619 ms` ungraphed in linear projections (`48.804 ms` graphed). Attention (`0.554 ms`), norms/SwiGLU (`0.890 ms`), and all 24 runtime `FWHT-256` transforms (`0.584 ms`) are minor (`~2 ms` combined).

2. **How does the frozen Q4 representation perform through conventional FP16 GEMM?**
   Persistent same-Q4 FP16 (`G2_recon_fp16_cublas_host`) cuts `Q32` from `48.804 ms` (`G1`) down to **`4.309 ms` (`115,105 tok/s`)** and `SQ` from `2.262 ms` to **`0.908 ms`**, matching `G0 Sovereign FP16` (`4.222 ms` Q32, `0.991 ms` SQ) — proving the deficit was purely arithmetic consumption (`AC-H01`), though `G2` costs `392.0 MiB` VRAM (`+196 MiB` bloat).

3. **Can tile-local decoding recover substantial Tensor Core throughput?**
   **Yes — decisively (`AC-H02`).** `G5_tensor_crystal_host` (persistent packed Q4, zero expanded weights, `196.0 MiB` VRAM, `323.3 ms` load) executes `Q32` in **`4.920 ms` (`100,811 tok/s`)** and `SQ` in **`0.996 ms`** (`9.9×` faster than `G1`, beating both the `<= 10 ms` target and `6–8 ms` stretch target!). With device embeddings (`G5_dev`, `384.0 MiB`), `Q32` reaches **`4.558 ms` (`108,822 tok/s`)** and `SQ` **`0.959 ms`**.

4. **Does fragment-native packing reduce hot-path transformation cost?**
   **Yes (`AC-H03`).** Offline repacking into `[ng, N/8, 32, 8]` fragment order (`G5`) + `1 KiB` shared paired-LUT eliminates runtime SoA byte gathering (`G4`), beating `G4` across every shape (`QKV M=496`: `0.0477` vs `0.0656 ms`; `GATEUP M=496`: `0.1022` vs `0.1389 ms`; `M=14` `QKV`: `0.0142` vs `0.0154 ms`) and even beating `cuBLAS FP16` on `QKV` (`36.80` vs `33.50 TFLOP/s`) and `O` (`26.47` vs `21.56 TFLOP/s`).

5. **Is existing AVX2 integer arithmetic provably safe?**
   **Yes for saturation (`AC-H05`), with one `NaN`/`Inf` edge fix applied in `P2`.** C00's `Avx2Int8Shuffle` uses `_mm256_abs_epi8(w)` (`<= 127`) × `_mm256_sign_epi8(x, w)` (`<= 127`) instead of `+127` offset, bounding pair products at **`32,258 <= 32,767`** (`i16` safe) and `256`-group lanes at `<= 516,128` (`i32` safe). Exhaustive `INT8` verification (`INTEGER-SAFETY-RECEIPTS.json`) matched `i64` reference to `9.90e-5` relative error, while `P2` added explicit nonfinite row isolation (`nan_iso=true, inf_iso=true`).

6. **Which CPU row-tile geometries provide useful reuse?**
   Among compact `55.76 MiB` AVX2 integer kernels (`8` cores), **`P3_i8_m4n2` (`M_tile=4 × N_tile=2`)** wins batch throughput at **`840.1 tok/s` (`D24 = 3,063.99 ms`)** vs `P1` (`811.8 tok/s`), `P3_i8_m8n1` (`801.9 tok/s`), `P3_i8_m2n4` (`799.7 tok/s`), and `P0 ORT Q4F16` (`606.7 tok/s`), while `P1` remains fastest on single-query (`SQ = 22.60 ms` vs `P3_m4n2 24.21 ms`).

7. **Which reconstruction lifetimes are economically favorable?**
   Empirical crossover (`AC-H06`):
   - **GPU:** Both **tile-local MMA (`G5`, `196 MiB`, `4.92 ms` Q32)** and **projection-local decode + `cublas` (`G3`, `214 MiB`, `4.17 ms` Q32, `28.40 ms` D24)** dominate persistent FP16 (`G2`, `392 MiB`) and C00 SIMT (`G1`, `48.8 ms`). `G3` is fastest on `Q32`/`D24` (`119k tok/s`) for `+18 MiB` scratch; `G5` is fastest on `SQ` (`0.996 ms` host / `0.959 ms` dev) with zero transient scratch.
   - **CPU:** Tile-local `i8` (`P1`/`P3_i8_m4n2`) wins `SQ` (`22.6–24.2 ms` vs `P5 34.3 ms`); **projection-local F32 decode + SGEMM (`P5`, `<= 18 MiB` scratch)** wins large batches (`Q32 = 510.04 ms`, **`D24 = 2,748.96 ms = 936.4 tok/s`**) with zero `i8` operand loss (`cos_fp16 = 0.97239`).

8. **Does activation-product lookup earn its generation and storage cost?**
   **No.** `P6_pair_act_lut` ran at **`20.6 tok/s` (`D24 = 124.7 s`)** because generating `32,768` FP32 LUT entries per `256`-group per token exceeds amortization at Jina matrix widths (`N = 768..6144`).

9. **Can arithmetic throughput improve without changing the frozen numerical model?**
   **Yes (`AC-H07`).** `G5` matches C00 `G1` on `Q32` at **`min_cos = 0.999998`** (`768d`), `0.999998` (`512d`), `0.999999` (`256d`) on `507` queries and `0.999980` across `507` documents — passing Gate B (`>= 0.9999` screening objective) while cutting `Q32` latency **`9.9×`**.

10. **Does the existing ORRÆA index remain compatible?**
    **Yes (`ORRAEA-COMPATIBILITY.json`).** Querying frozen `jina_v5_nano_q4f16.b4.phxq1` gives **`R@1 = 0.800`, `MRR@10 = 0.8572`, `nDCG@10 = 0.7093` (`G5`) / `0.7193` (`P3 CPU`)**, `top1_agree = 0.900` (matching C00 `G1`).

11. **Do quality-adjusted improvements survive untouched evaluation?**
    **Reported with honest qualification (`HOLD`).** Local audit showed `dev_queries_b3_fresh_dev` (`0/35`) and `dev_queries_p3_fresh_dev` (`0/43`) have no relevant span IDs in either local corpus; used as a `44`-query ranking-agreement control (`top1_agree = 35/44`, `min_cos = 0.96735`), this is **not** relevance evidence. On developmental `5,040`-span `H0-Scale`, `C01_G5_C6B` achieves `nDCG@10 = 0.5485` vs `FP16 0.5263` (`95% CI [-0.0085, +0.0554]`, `0/29` flips). No new non-inferiority claim is asserted beyond this bounded evidence.

12. **Which execution body is preferable under each physical workload regime?**
    - **GPU uncontended bulk (`> 420 MiB` VRAM):** `G0 Sovereign FP16` or `G5_dev` (`4.56 ms` Q32, `0.96 ms` SQ).
    - **Compact GPU / fast cold start (`~196–214 MiB` VRAM, `~323 ms` load):** **`G5_host`** (best `SQ = 0.996 ms`, `0` scratch) or **`G3_projlocal`** (best `Q32 = 4.17 ms`, `D24 = 28.40 ms`).
    - **GPU busy / zero-VRAM budget:** **`C01 CPU`** (`P1`/`P3_i8_m4n2` for `M <= 32`, `P5_proj_local_f32` for `M > 32`), running concurrently with GPU `G5` at **`0.997×`** latency (zero interference) and with CPU `5,040`-span retrieval at `1.022×`.

13. **What reusable computational organs have emerged?**
    `arith.rs` (`1 KiB` paired-LUT fragment MMA), `tensor_crystal.rs` (`G1/G2/G2b/G3/G5` varlen CUDA Graph engine), and `c01_kernels.rs` (audited `i8` safety verifier, `P3_i8_m4n2`, `P5_proj_local_f32`).

14. **Which attractive mechanisms failed, and why?**
    `P6_pair_act_lut` (LUT generation cost exceeds `N <= 6144` reuse), `P4_tile_f32_m4n2` (`vpermps` 4× lower lane density than `vpmaddubsw`), `wm4_nt4` MMA (`238` regs/thread limits occupancy), and `Split-K > 1` on `M = 496` (reduction overhead).

---

## Build & Reproduction Instructions

```powershell
Set-Location "C:\code land\clean-rust\experiments\crystallis-c01"
$env:PATH = "C:\Users\shuga\AppData\Local\Programs\Python\Python313\Lib\site-packages\torch\lib;C:\code land\clean-rust\node_modules\@huggingface\transformers\node_modules\onnxruntime-node\bin\napi-v6\win32\x64;$env:PATH"
cargo test --offline --workspace
cargo build --offline --release --bin crystallis-cli
D:\cargo-targets\crystallis-c01\release\crystallis-cli.exe arith
D:\cargo-targets\crystallis-c01\release\crystallis-cli.exe c01-full
```

All 18 deliverables reside in [deliverables](file:///C:/code%20land/clean-rust/experiments/crystallis-c01/deliverables) and are integrity-checked by [SHA256SUMS](file:///C:/code%20land/clean-rust/experiments/crystallis-c01/deliverables/SHA256SUMS).
