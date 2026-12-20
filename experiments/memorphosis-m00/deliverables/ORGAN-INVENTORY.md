# ORGAN INVENTORY · MEMORPHOSIS M00

| Organ | Location | Status | Supported Scope & Measured Performance |
|---|---|---|---|
| `GgufFile` + `HadamardConfig` | `memorphosis-core::gguf` | Production-ready experimental | Zero-copy mmap GGUF v3 parser, `PTQ1_0`/`Q4_0`/`Q8_1` & Hadamard config |
| `repack_ptq1_soa_parallel` (`1.75 bpw`) | `memorphosis-engine::weights` + `ptq1_soa_k_major_4warp_f32` | Winner (`M-H02` revised) | Coalesced 128B warp reads, **0 byte overhead**, **302.2 GB/s** (`11.86x` over native AoS) |
| `fused_rmsnorm_signs_fwht_5120` | `memorphosis-cuda::kernels` | Verified exact (`diff < 1e-4`) | Eliminates 4 MiB dense Hadamard tensor + 3 graph nodes/norm |
| `fused_conv1d_silu_step` + `gdn_recurrent_step_tiles_f32` | `memorphosis-cuda::kernels` | Verified exact (`l_out-0` diff `0.027%`) | Exact DeltaNet `48x128x128` transposed state + rolling Conv1D |
| `full_attn_qkv_prep_dyn_f32` + `gqa_flash_decode_dyn_fp16_f32` | `memorphosis-cuda::kernels` | Verified exact (`l_out-3` diff `0.064%`) | NeoX partial RoPE (`n_rot=64`, `1e7`) + 6:1 GQA inside immutable CUDA Graph |
| `CpuPtq1Embedding` (`token_embd`) | `memorphosis-cpu` | Winner (saves `265 MiB` VRAM) | **`3.8 us` p50** CPU row dequant + inverse FWHT -> `20 KiB` async H2D |
| `CpuPrefixKvCache` (`TileKV` AVX2/FMA/F16C) | `memorphosis-cpu` | Fallback overflow tier | Bit-exact LSE composition with GPU suffix; slower than VRAM (`~9 ms/1K`) |
| `CudaGraphExec` Dynamic DAG | `memorphosis-cuda::driver` + `engine` | Winner (**`11.65x`** launch reduction) | Single replay across all 64 layers + fused argmax (`102 us` launch floor) |
| `GpuStageSnapshot` + `HostSessionSnapshot` | `memorphosis-engine::state` | Verified exact (`accept=0,1` & suspend) | Sub-millisecond D2D transactional DeltaNet rollback + fast RAM session park |
| `synthesize_execution_plan` | `memorphosis-core::physical_ir` | Validated on held-out regimes | Memory-driven policy selector (`PREDICTION-ATLAS.json`) |
