# Functional Geometry Atlas (`SBP-06 Stage B`)

## 1. Exact `float64` Reference Validation (`d=32`, `q=4`)
- Static snapshot readout error $\max |M K_P - Y R|$: `8.882e-15` (tol `1.14e-09`).
- Dynamic additive closure $Y' = Y + \Delta M U$ (`1, 10, 100` updates): `{"1": 8.881784197001252e-15, "10": 8.881784197001252e-15, "100": 1.7763568394002505e-14}`.
- Indistinguishable matrix twin $M' = M + v w^\top$ ($U^\top w = 0$): snapshot difference = `1.332e-15`, unprotected query difference = `17.1639`.

## 2. Decisive Low-Variance Protected Regime (`R1_lowvar_decisive`, `d=32`, `k=2`, `120` EVAL eps)

| Arm | Pers (B) | Peak (B) | Vs Full (%) | Recon Err | Protected Err | Outside Err | Rotated Err | Aux Cap (2048B) |
|---|---|---|---|---|---|---|---|---|
| `B0_full_packed_fp32` | `4096` | `4096` | `+0.0%` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | `0.0000` |
| `B1_direct_snap_k2` | `528` | `656` | `+87.1%` | `0.9993` | `0.0000` | `1.0000` | `0.7071` | `0.7500` |
| `B1b_direct_snap_k16_highrank` | `5120` | `5376` | `-25.0%` | `0.7296` | `0.0000` | `3.1494` | `2.2270` | `0.0000` |
| `B2_ordinary_svd_r4` | `1040` | `2064` | `+74.6%` | `0.1448` | `1.0000` | `1.0000` | `1.0000` | `0.5000` |
| `B3_task_weighted_svd_r4` | `1296` | `3344` | `+68.4%` | `0.5073` | `0.0000` | `1.0000` | `0.7071` | `0.3750` |
| `B4_random_proj_r4` | `1040` | `1296` | `+74.6%` | `0.9368` | `2.1199` | `2.1928` | `2.2166` | `0.5000` |
| `B5_int8_quantized` | `1152` | `1408` | `+71.9%` | `0.0054` | `0.0345` | `0.0340` | `0.0341` | `0.4375` |
| `B6_no_memory_zero` | `0` | `0` | `+100.0%` | `1.0000` | `1.0000` | `1.0000` | `1.0000` | `1.0000` |

## 3. Structural Takeaways (`C3-05` & Scope Boundaries)
- **Low-variance capability paradox (`B2`):** Unweighted SVD (`B2_ordinary_svd_r4`) achieves compact reconstruction error (`0.1448`) while suffering catastrophic loss on the decisive protected axis (`1.0000`).
- **Functional Economy vs High-Rank Reversal:** `B1_direct_snap_k2` reduces persistent bytes by `+87.1%` (`528 B` all-in vs `4,096 B`) with near-zero protected error (`0.000000`), **but** fails outside `span(U)` (`1.0000`) and rotates poorly (`0.7071`) where `B5_int8_quantized` dominates (`0.0340`). Growing snapshot rank to `k=16` (`5,120 B`) exceeds `Full M` (`4,096 B`).
- **Post-Update Closure (`R3`):** Direct snapshot keeps exact protected error `0.000000` across 10 additive updates cleanly.
