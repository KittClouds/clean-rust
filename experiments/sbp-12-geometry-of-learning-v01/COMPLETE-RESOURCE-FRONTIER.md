# COMPLETE RESOURCE FRONTIER (`T4K..T64K`)

- **Pre-EVAL Source Freeze Verification:** simulation exec drift = `0` (`Gate_H_exec=True`), total file drift = `1` (`['src/build_sbp12_deliverables.py']`).

| Tier | Persist/Peak Cap | dc_fd_fp64 MSE (Peak B) | dc_fd_fp32 MSE (Peak B) | packed_rls_fp32 MSE (Peak B) | packed_rls_fp64 MSE (Peak B) |
|---|---|---|---|---|---|
| T4K | 4096/8192 | BLOCKED | 3.5960 (7520) | BLOCKED | BLOCKED |
| T8K | 8192/16384 | 3.5960 (14976) | 0.3478 (14464) | BLOCKED | BLOCKED |
| T16K | 16384/32768 | 0.3478 (28864) | 0.3478 (14464) | 0.0000 (9152) | BLOCKED |
| T32K | 32768/65536 | 0.3478 (28864) | 0.3478 (14464) | 0.0000 (9152) | 0.0000 (18240) |
| T64K | 65536/131072 | 0.3478 (28864) | 0.3478 (14464) | 0.0000 (9152) | 0.0000 (18240) |
