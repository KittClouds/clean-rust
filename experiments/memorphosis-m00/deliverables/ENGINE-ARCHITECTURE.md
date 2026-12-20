# ENGINE ARCHITECTURE · MEMORPHOSIS M00

## 1. Workspace Crates
- `memorphosis-core`: GGUF v3 parser, `PTQ1_0` / `Q4_0` / `Q8_1` math, `FWHT-1024`, memory anatomy, and Physical IR synthesizer.
- `memorphosis-cuda`: Pure-Rust `libloading` loader for `nvcuda.dll` + `cudart64_12.dll` + `nvrtc64_120_0.dll` JIT compiling SM 8.6 PTX (`no nvcc required`), CUDA Graph capture/launch, and 18 specialized kernels (`kernels.rs`).
- `memorphosis-cpu`: Multi-core `rayon` + runtime-detected `AVX2/FMA/F16C` `CpuPrefixKvCache` (`TileKV` FP16/Q8), realistic L3 eviction probe, and host `PTQ1_0` embedding lookup.
- `memorphosis-engine`: End-to-end 27B Bonsai 2.5 engine (`BonsaiWeights`, `InferenceState`, `BpeTokenizer`, `BonsaiEngine`) with immutable dynamic-position CUDA Graph decode, `blk.64` Q4_0 MTP drafting, GPU D2D transactional verify/rollback, and Hybrid CPU+GPU LSE attention.
- `memorphosis-cli`: Experiment & deliverable orchestrator (`anatomy`, `observatory`, `bench`, `finalize`).

## 2. Memory Footprint on RTX 3080 12GB (`1.75 bpw` SoA Win)
- Trunk `48` DeltaNet + `16` FullAttn (`1.75 bpw` K-major `[nb, 7, n_rows]` SoA) + `output.weight` + `blk.64` MTP (`240 MB`) + F32 norms = **`~5.54 GiB`** (ZERO weight bloat vs GGUF `PTQ1_0`).
- `token_embd.weight` (`265 MiB`): pinned on CPU (`3.8 us` p50 host lookup + `20 KiB` async H2D).
- Rolling + Transactional Stage + KV (`4096` cells): **`~371 MiB`** (`~4.37 GiB` free VRAM remaining on active desktop!).

## 3. Immutable Dynamic-Position CUDA Graph (`ensure_decode_graph`)
- Captures all `64` transformer layers + `ptq1_soa_lm_head_fused_argmax` + `reduce_block_argmax_f32` into one `CudaGraphExec` (`~102 us` graph launch baseline vs `~1188 us` eager 64-launch overhead).
- Reads `(pos, pos + 1)` from `d_step_pos` via `full_attn_qkv_prep_dyn_f32` and `gqa_flash_decode_dyn_fp16_f32` so growing KV context never invalidates or re-captures the graph.

## 4. Measured Observatory Parameters (`MACHINE-ATLAS.json`)
- `ptq1_native_4k_gb_s`: **25.7 GB/s** vs `ptq1_soa_k_major_4warp` (`1.75 bpw`): **334.0 GB/s** (**13.02x** speedup).
- `eager_64_launch_us`: **581.4 us** vs `cuda_graph_64_replay_us`: **83.0 us**.
- `cpu_l3_bw_gb_s`: **33.5 GB/s**, `cpu_dram_bw_gb_s`: **27.9 GB/s**.
