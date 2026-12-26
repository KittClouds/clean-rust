# ACT-a001 · Native Performance Economics & Negative Results

Platform: **AMD Ryzen 7 5800X3D**, Odin `dev-2026-12-nightly:709b1cf`, bounds checks ON, single-threaded (`ACT-A001-BENCH.csv`):

| Kernel | Elems | Total (`us`) | Per Element | Throughput / Note |
| --- | ---: | ---: | ---: | --- |
| `relu_q8` | `4,194,304` | `1,028` | **`245 ps`** | `4.08 B/s` |
| `pwl_silu_32B` | `4,194,304` | `4,208` | **`1.003 ns`** | `997 M/s` (`32 B` ROM, `3 ULP` max) |
| `flexpwl_silu_48B` | `4,194,304` | `4,559` | **`1.086 ns`** | `921 M/s` (zero `*` multiplies, `+8.3%` vs PWL) |
| `dense_swiglu_q8` | `4,194,304` | `8,217` | **`1.959 ns`** | `510 M/s` (full-width `i64` product + sym rounding) |
| `sobol64_mul_incl_enc` | `1,048,576` | `78,523` | `74.885 ns` | **`38.2×` slower than `dense_swiglu_q8`** when encoding is charged |
| `composed_400_large_margin_rmq` | `400` nets | `639` | `1.598 us/net` | `626k` certified 8-lane nets/sec |

## Honest Negative Results & Boundaries

1. **`sobol64_mul_incl_enc` loses `38.2×` to `dense_swiglu_q8`** in general dense execution once threshold encoding is charged — bitstream gating belongs only to pre-encoded or event-driven regimes.
2. **Naive endpoint-only interval propagation fails `1,363/2,000` (`68.15%`)** on intervals crossing SiLU's dip (vs `0/2,000` dip-aware block-64 RMQ).
3. **Correlated streams collapse to `1,024/4,096 (25.0%)` max error** vs Sobol 64-bit `135/4,096 (3.296%)`.
4. **Random and cancellation-heavy composed networks save `0.00%`** under uniform stage reveal (vs `36.00%` on `large_margin`).
5. **`BOUND_REAL` remains `HOLD`:** analytic inequalities (`u·e^-u`, `phi(u)`, `h²/8 · sup |r''|`) are not yet executed via rigorous rational interval arithmetic.
6. **`FlexPWL` compact packing is `48 B`** (`16 B` base + `16 B` dict + `16 B` pair IDs), transparently `16 B` larger than `32 B` PWL.
