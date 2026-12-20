# CRYSTALLIS C00 · Sovereign GPU Crystal Architecture (SM 8.6)

**Crate:** [crates/crystallis-cuda/src/lib.rs](file:///C:/code%20land/clean-rust/experiments/crystallis-c00/crates/crystallis-cuda/src/lib.rs)
**Compiler/Runtime:** Pure Rust CUDA Driver (`nvcuda.dll`), NVRTC runtime PTX compilation targeting `--gpu-architecture=compute_86` (`RTX 3080`, `70` SMs), CUDA Graph capture + replay per `(total_tokens, batch_size)` bucket.

## 1. Key Structural & Kernel Innovations

1. **Coalesced Structure-of-Arrays (SoA) Q4 Storage (`[ng, out_dim, 32]` `u32`):**
   - Each 256-weight input group is split across 8 `u32` packed words (`32` nibbles across `4` warps / `32` threads × `8` weights) laid out with `out_dim` contiguous per group slice so warp reads of weights (`ld.global.u32`) coalesce with `100%` sector utilization across consecutive output rows.
   - FP16 group scales (`__half2float`) are similarly transposed `[ng, out_dim]` for coalesced loads.
   - Total GPU trunk VRAM allocation: **`57,547,776 B` (`54.88 MiB`)** (down `74.6%` from FP16's `216.04 MiB`).
2. **Fused Normalization + Signs + 256-Wide Warp FWHT:**
   - Dedicated shared-memory CUDA kernels (`embed_rmsnorm_fwht256`, `hostemb_rmsnorm_fwht256`, `skip_rmsnorm_fwht256`, `signs_fwht256`) compute RMSNorm (`eps=1e-5`) or residual+RMSNorm, apply `sign_j` in registers, and execute an 8-stage butterfly `H_256 / 16` via `__shfl_xor_sync` inside 32-thread warps without round-trips to global memory.
   - Shared across Q/K/V (`Bus 0`) and Gate/Up (`Bus 2`).
3. **8-Row Cooperative Shared-Memory Q4 GEMM (`crystallis_q4_soa_gemm_f16`):**
   - Keeps active inputs `x_rot` in `__shared__ float` across 8 output rows per warp/block, unpacks nibbles `idx = (word >> (4 * n)) & 0xF` directly from 16-entry constant/shared centroid LUT (`float c_lut[16]`), multiplies by `__half2float(scale)`, accumulates `FP32` FMA across the 256-group, and writes FP16 output without materializing FP16 weights in VRAM.
4. **Donor Attention & Activation Stack + CUDA Graph Capture:**
   - Retains the donor Sovereign padding-free varlen layout (`rope_qk_inplace`, `varlen_flash_attn`, `fused_swiglu`, `final_pool_mrl_l2norm`) and captures full transformer graphs (`cuStreamBeginCapture` / `cuGraphLaunch`) per `(T, B)` shape, avoiding host kernel launch jitter.

## 2. Two Token Embedding Placement Modes

| Arm | Placement | Trunk VRAM | Embed VRAM | Workspace VRAM | Free VRAM After Load | Load Latency | `SQ_graph` (14t) | `SQ_eager` | `Q32_graph` (496t) | `D24_graph` (2574t) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `CRY_GPU_DEV_Q4` | Device FP16 | `54.88 MiB` | `187.88 MiB` | `108.80 MiB` | `10,757 MiB` | `1,182.9 ms` | **`1.857 ms`** | `2.242 ms` | **`42.468 ms`** (`11,679 tok/s`) | `251.532 ms` (`10,233 tok/s`) |
| `CRY_GPU_HOST_Q4` | Host-Pinned Paged DMA | `54.88 MiB` | **`0.00 MiB`** | `108.80 MiB` | **`10,945 MiB`** | **`169.7 ms`** (`7.0×` faster!) | `1.906 ms` | `2.150 ms` | `43.377 ms` (`11,435 tok/s`) | **`231.799 ms`** (`11,104 tok/s`) |

## 3. Architectural Diagnosis: Why Sovereign CUDA FP16 (`cublasGemmEx`) Leads Batch Throughput

- On a `496`-token batch (`Q32`), FP16 weight reads through **Ampere FP16 Tensor Cores (`cublasGemmEx`)** consume `113.2M weights` over `496` rows, achieving ~56 GFLOPs/ms (`122,833 tok/s`, `4.038 ms`), whereas custom SIMT FP32 FMA LUT decoding in `crystallis_q4_soa_gemm_f16` (1 thread × 8 weights without Tensor Core DPAS/WMMA MMA utilization or multi-token `M`-tiling) limits execution to **`11,679 tok/s` (`42.468 ms`)**.
- However, in **Regime I (single-query `14` tokens)**, kernel dispatch and weight bandwidth equalize the gap dramatically: `CRY_GPU_DEV_Q4` reaches **`1.857 ms`** (within `0.90 ms` of Sovereign CUDA FP16 `0.960 ms`, and **`12.5×` faster than ORT CPU Q4F16 `23.24 ms`**) while `CRY_GPU_HOST_Q4` cuts **cold load latency by `7×` (`169.7 ms` vs `1,157–1,183 ms`)** and trims VRAM footprint to just **`186 MiB` total** (`0` embed VRAM).
