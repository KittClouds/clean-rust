# ORGAN INVENTORY · MEMORPHOSIS M01 · MONOID Attention

| Organ | Location | Status | Measured Scope & Contract |
|---|---|---|---|
| `AttentionState<D>` + `attention_reference_fp64` | `memorphosis-core::monoid` | Verified exact (`max_err <= 8.2e-7`) | Commutative/associative monoid, explicit `lp <= 0` empty skip |
| `monoid_attn_stage_a_grouped_fp16` (`r=3,6`) | `memorphosis-cuda::kernels` | Default (`A5`) | `16 KiB` cooperative `SUB_K=16` SMEM KV tiles, 48 regs, `0 B` spill, `62.5%` occ (`r=6`) |
| `monoid_attn_stage_a_r1_fp16` (`r=1`) | `memorphosis-cuda::kernels` | Baseline control | `38 regs`, `0 B` SMEM, no barriers |
| `monoid_attn_stage_b_merge_gate_fp16` | `memorphosis-cuda::kernels` | Default (`A5`) | Exact sequential partial fold + sigmoid gate epilogue, `34 regs`, `100%` occ |
| `device_properties` + `kernel_resources` | `memorphosis-cuda::driver` | Live verified | Queries `nvcuda.dll` attrs + `cuOccupancyMaxActiveBlocksPerMultiprocessor` |
| `monoid_a5_policy` + Context-Bucketed Graphs | `memorphosis-engine::lib` | Default engine path | Buckets `[256..8192]`, `1.51 MiB` A5 working arena, runtime `M00BaselineA0` fallback |
| `monoid_attn_stage_a_multirow_fp16` (`A6`) | `memorphosis-cuda::kernels` | **Negative result** | Verified functionally (`<= 3.7e-7` err), disabled by default due to `288 B/thr` spill |
