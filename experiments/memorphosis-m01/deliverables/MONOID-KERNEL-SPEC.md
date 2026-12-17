# MONOID KERNEL SPECIFICATION · NVRTC SM 8.6

## Measured Driver Resource & Occupancy Audit (`cuFuncGetAttribute`)

| Kernel | Block Size | Regs/Thr | Static SMEM (B) | Local Mem (B) | Active Blk/SM | Active Warps/SM | Occupancy (%) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `gqa_flash_decode_dyn_fp16_f32` | 256 | 27 | 32 | 0 | 6 | 48/48 | 100.0% |
| `monoid_attn_stage_a_r1_fp16` | 32 | 38 | 0 | 0 | 16 | 16/48 | 33.3% |
| `monoid_attn_stage_a_grouped_fp16` | 64 | 48 | 16384 | 0 | 5 | 10/48 | 20.8% |
| `monoid_attn_stage_a_grouped_fp16` | 96 | 48 | 16384 | 0 | 5 | 15/48 | 31.2% |
| `monoid_attn_stage_a_grouped_fp16` | 192 | 48 | 16384 | 0 | 5 | 30/48 | 62.5% |
| `monoid_attn_stage_a_multirow_fp16` | 96 | 48 | 16384 | 288 | 5 | 15/48 | 31.2% |
| `monoid_attn_stage_a_multirow_fp16` | 192 | 48 | 16384 | 288 | 5 | 30/48 | 62.5% |
| `monoid_attn_stage_b_merge_gate_fp16` | 256 | 34 | 0 | 0 | 6 | 48/48 | 100.0% |

## Selected `A5` Policy & Persistent Scratch Arena
- `t_end <= 512` (buckets `256, 512`): `monoid_attn_stage_a_grouped_fp16` with `r=3, C=64`
- `512 < t_end <= 4096` (buckets `1024, 2048, 4096`): `monoid_attn_stage_a_grouped_fp16` with `r=6, C=64`
- `t_end > 4096` (bucket `8192`): `monoid_attn_stage_a_grouped_fp16` with `r=6, C=128`
- Persistent `monoid_pm`/`monoid_pl`/`monoid_pu` buffers support up to `MAX_MONOID_PARTS=128` (`3.02 MiB`), while `A5` active partitions stay `<= 64` (`1.51 MiB` working arena).
