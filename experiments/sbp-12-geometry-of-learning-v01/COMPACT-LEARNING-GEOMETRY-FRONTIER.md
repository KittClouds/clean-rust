# COMPACT LEARNING GEOMETRY FRONTIER (`Stage B · 16 Cells`)

- **Primary Gate B (`B08_d64_rot_k100_K128 @ 8 KiB / 16 KiB`):** `PASS=False` (cand `dc_fd_metric_proj=0.114905` vs best ordinary `bounded_replay_cg_fp32=0.101405`, diff `-0.013500`, rel `-13.31%`, df=4 CI `[-0.046842, 0.019843]`, full RLS ref `0.000000`, R `-0.13313`).

| Cell | d | kappa | rot | K | Best Cand (MSE) | Best Compact Ord (MSE) | Diff | Rel% | Full RLS | R |
|---|---:|---:|:---:|---:|---|---|---|---|---:|---:|
| B01_d32_diag_k10_K64 | 32 | 10 | False | 64 | dc_fd_metric_proj (0.0428) | packed_exact_rls_fp32 (0.0000) | -0.0428 | N/A | 0.0000 | N/A |
| B02_d32_rot_k10_K64 | 32 | 10 | True | 64 | dc_fd_metric_proj (0.0488) | packed_exact_rls_fp32 (0.0000) | -0.0488 | N/A | 0.0000 | N/A |
| B03_d32_diag_k100_K64 | 32 | 100 | False | 64 | dc_fd_metric_proj (0.0414) | packed_exact_rls_fp32 (0.0000) | -0.0414 | N/A | 0.0000 | N/A |
| B04_d32_rot_k100_K64 | 32 | 100 | True | 64 | dc_fd_metric_proj (0.0473) | packed_exact_rls_fp32 (0.0000) | -0.0473 | N/A | 0.0000 | N/A |
| B05_d64_diag_k10_K128 | 64 | 10 | False | 128 | dc_fd_metric_proj (0.0968) | bounded_replay_cg_fp32 (0.0877) | -0.0091 | -10.4% | 0.0000 | -0.104 |
| B06_d64_rot_k10_K128 | 64 | 10 | True | 128 | dc_fd_metric_proj (0.1190) | bounded_replay_cg_fp32 (0.0877) | -0.0313 | -35.7% | 0.0000 | -0.357 |
| B07_d64_diag_k100_K128 | 64 | 100 | False | 128 | dc_fd_metric_proj (0.0804) | bounded_replay_cg_fp32 (0.1014) | +0.0210 | 20.7% | 0.0000 | 0.207 |
| B08_d64_rot_k100_K128 | 64 | 100 | True | 128 | dc_fd_metric_proj (0.1149) | bounded_replay_cg_fp32 (0.1014) | -0.0135 | -13.3% | 0.0000 | -0.133 |
| B09_d64_rot_k100_K32 | 64 | 100 | True | 32 | dc_fd_metric_proj (0.5785) | bounded_replay_cg_fp32 (0.5617) | -0.0168 | -3.0% | 0.5074 | -0.310 |
| B10_d64_rot_k100_K64 | 64 | 100 | True | 64 | dc_fd_metric_proj (0.3298) | bounded_replay_cg_fp32 (0.3178) | -0.0119 | -3.8% | 0.0081 | -0.039 |
| B11_d64_rot_k100_K256 | 64 | 100 | True | 256 | dc_fd_metric_proj (0.0205) | bounded_replay_cg_fp32 (0.0148) | -0.0057 | -38.7% | 0.0000 | N/A |
| B12_d8_rot_k100_K16 | 8 | 100 | True | 16 | dc_fd_metric_proj (0.0000) | block_ridge_fp64 (0.0000) | +0.0000 | 90.0% | 0.0000 | N/A |
| B13_d16_rot_k100_K32 | 16 | 100 | True | 32 | dc_fd_metric_proj (0.0028) | block_ridge_fp64 (0.0000) | -0.0028 | N/A | 0.0000 | N/A |
| B14_d64_rot_geom_k100_K128 | 64 | 100 | True | 128 | dc_fd_metric_proj (0.2571) | bounded_replay_cg_fp32 (0.2185) | -0.0386 | -17.7% | 0.0000 | -0.177 |
| B15_d64_rot_iso_k1_K128 | 64 | 1 | True | 128 | dc_fd_metric_proj (0.0904) | bounded_replay_cg_fp32 (0.0768) | -0.0136 | -17.7% | 0.0000 | -0.177 |
| B16_d64_rot_spiked_k1000_K128 | 64 | 1000 | True | 128 | dc_fd_metric_proj (0.1025) | bounded_replay_cg_fp32 (0.1420) | +0.0395 | 27.8% | 0.0000 | 0.278 |
