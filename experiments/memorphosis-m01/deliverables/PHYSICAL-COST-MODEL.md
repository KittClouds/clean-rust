# PHYSICAL COST MODEL & HELD-OUT VALIDATION

- **Frozen Calibration Set:** `L in {128, 512, 2048} x C in {64, 256, 1024}`
- **Frozen Held-Out Set:** `L in {256, 1024, 3584, 4096} x C in {128, 512}`

## Fitted Physical Roofline Parameters (Calibration Only)

| Parameter | Value |
|---|---:|
| `theta_0_launch_floor_us` | 12.6679 |
| `theta_cta_walk_r1_us_per_1k` | 330.7140 |
| `theta_cta_walk_r2_us_per_1k` | 313.3360 |
| `theta_cta_walk_r3_us_per_1k` | 266.0892 |
| `theta_cta_walk_r6_us_per_1k` | 259.4685 |
| `theta_dram_base_us_per_1k` | 14.0175 |
| `theta_dram_dup_us_per_1k` | 1.2167 |
| `theta_stage_b_us_per_part` | 0.0500 |

## Latency Prediction Accuracy
- Calibration Mean Error: Physical Roofline **9.56%** vs Simplified `A/P + BP + C` **94.45%**
- Held-Out Unseen `(L, C)` Mean Error: Physical Roofline **10.78%** (max **30.43%**) vs Simplified **63.24%** (max **188.52%**)
- `L=8192` Extrapolation Mean Error (Physical Roofline): **15.36%**

## Scheduling Regret Audit vs Baselines

| Context L | Pool | Oracle (p50..p95 us) | PhysModel (Regret) | Within Jitter | Simplified (Regret) | Fixed r6/C128 (Regret) | Heuristic L/8 (Regret) | Calib Lookup (Regret) |
|---:|---|---|---:|:---:|---:|---:|---:|---:|
| 256 | `all_measured` | A4_r6_C64 (31.6..58.3) | A4_r6_C64 (0.00%) | yes | A4_r6_C64 (0.00%) | 62.11% | 3.14% | r3_C64 (3.14%) |
| 256 | `held_out_tiles_only` | A3_r3_C128 (50.1..54.2) | A4_r6_C128 (2.11%) | yes | A4_r6_C128 (2.11%) | 2.11% | 0.00% | r3_C64 (0.00%) |
| 1024 | `all_measured` | A3_r3_C64 (32.4..56.3) | A4_r6_C64 (0.99%) | yes | A4_r6_C64 (0.99%) | 51.48% | 38.86% | r3_C64 (0.00%) |
| 1024 | `held_out_tiles_only` | A3_r3_C128 (45.1..75.8) | A4_r6_C128 (9.09%) | yes | A4_r6_C128 (9.09%) | 9.09% | 0.00% | r3_C64 (0.00%) |
| 3584 | `all_measured` | A4_r6_C64 (61.4..105.5) | A4_r6_C64 (0.00%) | yes | A1_r1_C64 (65.00%) | 8.33% | 191.67% | r3_C64 (41.67%) |
| 3584 | `held_out_tiles_only` | A4_r6_C128 (66.6..91.1) | A4_r6_C128 (0.00%) | yes | A4_r6_C128 (0.00%) | 0.00% | 169.23% | r3_C64 (30.77%) |
| 4096 | `all_measured` | A4_r6_C64 (65.5..102.3) | A4_r6_C64 (0.00%) | yes | A1_r1_C64 (60.94%) | 6.15% | 177.69% | r3_C64 (53.12%) |
| 4096 | `held_out_tiles_only` | A4_r6_C128 (69.6..99.0) | A4_r6_C128 (0.00%) | yes | A4_r6_C128 (0.00%) | 0.00% | 161.59% | r3_C64 (44.25%) |
| 8192 | `all_measured` | A4_r6_C128 (94.2..177.2) | A4_r6_C128 (0.00%) | yes | A1_r1_C64 (101.09%) | 0.00% | 94.33% | r3_C64 (80.43%) |
| 8192 | `held_out_tiles_only` | A4_r6_C128 (94.2..177.2) | A4_r6_C128 (0.00%) | yes | A1_r1_C128 (80.43%) | 0.00% | 94.33% | r3_C64 (80.43%) |
