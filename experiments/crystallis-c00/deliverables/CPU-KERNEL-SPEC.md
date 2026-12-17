# CRYSTALLIS C00 · Native CPU Crystal Architecture (`AVX2 / FMA / F16C`)

**Crate:** [crates/crystallis-cpu](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/crates/crystallis-cpu/src/lib.rs) and [kernels.rs](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/crates/crystallis-cpu/src/kernels.rs)
**Verified Target ISA Flags:** `avx2 = true`, `fma = true`, `f16c = true`, `avx512f = false` (AMD Ryzen 7 5800X3D Zen 3).

## 1. Memory & Packing Architecture

- **Host-Resident Exact Token Embeddings:** `model.embed_tokens.weight` (`187.87 MiB` FP16) remains in ordinary DDR4 heap (`Host-Pinned` on GPU host arm); rows are gathered per token via F16C `_mm256_cvtph_ps` directly into the layer's token activation buffer.
- **No Full-Trunk Dequantization:** Packed matrices stay compacted in `[out_dim, in_dim]` row-major tiles of `256`-weight groups (`G = 256`, `128 B` nibble payload + `2 B` FP16 scale per group -> `54.88 MiB` raw, `55.76 MiB` including AVX2 kernel helpers). Only register-width (`4 rows × 8 cols` or `4 rows × 32 i8 lanes`) tiles are unpacked during GEMM.
- **Rotated Activation Sharing:** An 8-stage butterfly AVX2 `fwht_256_f32_avx2` (`D_j` signs fused into Stage 0) runs once on Bus 0 (`attn_in` shared by `q, k, v`) and once on Bus 2 (`mlp_in` shared by `gate, up`). Across `Q32`, rotation time is only `26.49 ms` out of `544.75 ms` (`4.86%`).

## 2. Implemented Packed Kernels

1. **`F32RegLut` (4-bit register LUT, 4-row reuse):**
   - Stores nibbles as two 4-row-interleaved planes per `256`-weight block (`4 × 128 B = 512 B` + `8 B` scale), expanding nibble indices via AVX2 32-byte permute LUT (`_mm256_permutevar8x32_ps`) or dual-lane lookup into 4 FP32 accumulators (`_mm256_fmadd_ps`).
   - `8w SQ (14 toks) = 48.11 ms`, `Q32 = 1070.85 ms`, `D24 = 5889.45 ms` (`min_cos = 0.97239`).
2. **`Avx2Int8Shuffle` (Winning 4-bit Integer Activation Kernel — `CR-H08` Winner):**
   - Quantizes `x_rot` per 256-group symmetrically to `int8` (`scale_x = max_abs(x_rot) / 127.0`), packs adjacent nibbles cleanly in 32-element SIMD blocks, and decodes the symmetric Lloyd-Max codebook directly into `i8` scaled centroids (`c_q = round(c_j * 127 / c_max)`) inside `__m256i` via `_mm256_shuffle_epi8` (`vpshufb`).
   - Multiplies unsigned-adjusted inputs × signed codebook weights via `_mm256_maddubs_epi16` (`vpmaddubs_epi16`) and accumulates across pairs via `_mm256_madd_epi16` (`vpmaddwd`) across 4 output rows simultaneously, converting to FP32 once per `256`-group to apply `scale_w * scale_x * lut_norm`.
   - **Result:** `8w SQ = 26.14 ms` (`535.5 tok/s`, **`1.84×` faster than `F32RegLut`**), `Q32 = 569.79 ms` (`870.5 tok/s`), **`D24 = 3218.32 ms` (`799.8 tok/s` — beats ORT `Q4F16` `3621.8 ms` / `710.7 tok/s`)**, while matching FP16 at **`min_cos = 0.97221`** (`Q4_F32RegLut`: `0.97239`, `< 0.0002` int8 quantization difference).
   - Component time breakdown (`Q32`, single pass `544.75 ms`): Linear `427.49 ms` (`78.5%`), Norm/SwiGLU `76.72 ms` (`14.1%`), Rotation `26.49 ms` (`4.9%`), Attention `4.80 ms` (`0.9%`), Embed/Pool `< 0.7 ms`.
3. **`Q3Packed` (3-bit LUT, `42.26 MiB`):** Decodes sequential packed 3-bit offsets (`96 B` / 256 weights) into register float LUTs. Slow (`SQ = 204.29 ms`) because unaligned bit extraction dominates without SIMD nibble support, and poor semantic quality (`min_cos = 0.89427`).
4. **`Q2SignMagBitPlane` (`55.76 MiB` structural pad; unoptimized bitmask path) & `Q2RegLut`:** Implement the exact symmetric 2-bit bitplane algebra $c^T x = a \sum s_i x_i + (b-a)\sum s_i m_i x_i$ (verified in `symmetric_2bit_bitplane_algebra_identity` unit test) and 2-bit LUT fallback, achieving `165.2 tok/s` (`Q2SignMagBitPlane`) vs `73.4 tok/s` (`Q2F32RegLut`) — `2.25×` kernel speedup on 2-bit, though 2-bit semantics collapse (`min_cos = 0.394`). Note: CLI stdout printed `4.06 MiB` on `Q2_F32RegLut` due to a display-only `x.0` projection counter bug in `exp_defg.rs:304`; true Q2 raw packed weights are `27.88 MiB`.

## 3. CPU Scaling & V-Cache Survival (Zen 3)

- **Token × Worker Sweep (`Q4_Avx2Int8Shuffle`):** Scales cleanly up to `w = 8` physical cores (`t=8: 31.70 -> 14.56 ms`; `t=512: 2,680.58 -> 1,144.81 ms`), with modest SMT gain at `w = 16` (`t=8: 12.73 ms`; `t=64: 113.92 -> 82.65 ms`).
- **L3 V-Cache Survival Probe (`14 toks`, `8w`):** Warm repeated `Q4_Avx2Int8Shuffle` = **`22.65 ms`** vs explicitly streaming-evicted `128 MiB` thrash before each query = **`23.51 ms`** (`+0.86 ms`, **`1.038×` cold/warm ratio**). **Critical nuance:** On Ryzen 7 5800X3D, even `2.26 GB/token` GEMM arithmetic (`1.8 GFLOP` for 14 tokens across `vpmaddwd`) is heavily compute/decoding bound (~`2.2–2.5 GB/s` weight consumption rate vs `87.1 GB/s` L3 bandwidth and `23.7 GB/s` DDR4 bandwidth), so `55.8 MiB` trunk streaming barely feels L3 eviction until linear throughput is raised `5–10×` (e.g., cached pre-quantized int8 microkernels or blocked GEMM `M >= 16`).
