# Associative Interference Atlas (`AM-A`, `AM-B`, `AM-C`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Stage:** `B4-Math` (Controlled Synthetic Mathematical Instruments Only)
- **WB-G9 Natural-Language Gate Status:** `NOT_EXECUTED_IN_B4_MATH` (no `DA-REG`/`DA-SELECT` evaluation or natural-language conclusions).

## 1. `AM-A`: Orthogonal Preservation (`d_key = 16, d_val = 6`)

Basis orthogonality max error: `2.567e-16`.

| Comparator | Single-Update Error (L2) | 7-Update Error (L2) | Analytical Expected (L2) | Frobenius Norm | `<= 1e-12` |
| --- | ---: | ---: | ---: | ---: | :---: |
| `AM0_OUTER_PRODUCT` | `1.362e-16` | `1.661e-16` | `0.000e0` | `2.828427` | `true` |
| `AM1_GLOBAL_DECAY_0_01` | `1.000e-2` | `6.793e-2` | `6.793e-2` | `2.732112` | `false` |
| `AM1_GLOBAL_DECAY_0_05` | `5.000e-2` | `3.017e-1` | `3.017e-1` | `2.396308` | `false` |
| `AM1_GLOBAL_DECAY_0_10` | `1.000e-1` | `5.217e-1` | `5.217e-1` | `2.070721` | `false` |
| `AM2_NORMALIZED_DELTA` | `1.298e-16` | `1.380e-16` | `0.000e0` | `2.828427` | `true` |
| `AM3_RELIABILITY_GATED_MAX` | `1.298e-16` | `1.380e-16` | `0.000e0` | `2.828427` | `true` |
| `AM4_SELECTIVE_ERASE_WRITE` | `1.298e-16` | `1.790e-16` | `0.000e0` | `2.828427` | `true` |

## 2. `AM-B`: Nonorthogonal Interference Sweep

- Max analytical identity error `||Delta v_hat_obs - beta (v - S k)(k^T q)||_2`: `3.002e-16`
- Zero-state unit-update norm at `cos = 0.35`: `0.350000000000000`

| Target `cos` | Zero-State `||Dv||_2` | Analytical Match Err | Prev Read Cos | Prev Read Err (L2) | New Acq Err | Ortho Probe Pert | 1-Step Restored `q` Err | 1-Step `k_t` Drift | AM4 Erase+Restore `q` Err | Kaczmarz-4 `q` Err | Kaczmarz-4 `k_t` Err |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `0.00` | `0.000000` | `8.441e-17` | `1.000000` | `0.000000` | `1.671e-16` | `8.442e-17` | `6.360e-17` | `0.000000` | `1.000e0` | `6.360e-17` | `0.000000` |
| `0.10` | `0.100000` | `1.666e-16` | `0.994937` | `0.100499` | `1.362e-16` | `1.144e-16` | `2.114e-16` | `0.010050` | `9.900e-1` | `1.671e-16` | `0.000000` |
| `0.25` | `0.250000` | `1.351e-16` | `0.966235` | `0.257694` | `1.001e-16` | `3.925e-17` | `9.310e-17` | `0.064424` | `9.375e-1` | `6.360e-17` | `0.000016` |
| `0.35` | `0.350000` | `1.991e-16` | `0.928841` | `0.370818` | `8.804e-17` | `1.388e-16` | `6.360e-17` | `0.129786` | `8.775e-1` | `7.850e-17` | `0.000239` |
| `0.50` | `0.500000` | `2.082e-16` | `0.832050` | `0.559017` | `1.678e-16` | `1.302e-16` | `1.648e-16` | `0.279508` | `7.500e-1` | `6.939e-17` | `0.004367` |
| `0.75` | `0.750000` | `1.249e-16` | `0.503871` | `0.937500` | `2.924e-16` | `6.799e-17` | `2.355e-16` | `0.703125` | `4.375e-1` | `2.793e-16` | `0.125141` |
| `0.90` | `0.900000` | `3.002e-16` | `0.206558` | `1.210826` | `1.415e-16` | `3.925e-17` | `1.279e-16` | `1.089744` | `1.900e-1` | `1.449e-16` | `0.579134` |
| `1.00` | `1.000000` | `1.274e-16` | `0.000000` | `1.414214` | `1.272e-16` | `6.206e-17` | `8.327e-17` | `1.414214` | `7.343e-17` | `6.206e-17` | `1.414214` |

## 3. `AM-C`: Competing Interpretations & Order Sensitivity

| Key Regime | Comparator | `||read_AB||_2` | `cos(read, vA)` | `cos(read, vB)` | Winner `A->B` | Winner `B->A` | Order Sensitivity (L2) | Flipped? |
| --- | --- | ---: | ---: | ---: | --- | --- | ---: | :---: |
| `SAME_KEY_COS_1_0` | `AM0_OUTER_PRODUCT` | `1.414214` | `0.707107` | `0.707107` | `TIE_BLENDED` | `TIE_BLENDED` | `0.000000` | `false` |
| `SAME_KEY_COS_1_0` | `AM1_GLOBAL_DECAY_0_25` | `1.250000` | `0.600000` | `0.800000` | `B` | `A` | `0.353553` | `true` |
| `SAME_KEY_COS_1_0` | `AM2_DELTA_OVERWRITE_1_0` | `1.000000` | `-0.000000` | `1.000000` | `B` | `A` | `1.414214` | `true` |
| `SAME_KEY_COS_1_0` | `AM2_DELTA_INTERP_0_5` | `0.707107` | `0.707107` | `0.707107` | `TIE_BLENDED` | `TIE_BLENDED` | `0.000000` | `false` |
| `SAME_KEY_COS_1_0` | `AM3_RELIABILITY_GATED_A95_B05` | `0.903884` | `0.998469` | `0.055317` | `A` | `A` | `0.067175` | `false` |
| `SAME_KEY_COS_1_0` | `AM4_ERASURE_ONLY_UNAUTH` | `0.000000` | `0.000000` | `0.000000` | `ERASED_ZERO` | `ERASED_ZERO` | `0.000000` | `false` |
| `SAME_KEY_COS_1_0` | `AM4_ERASE_AND_AUTH_WRITE` | `1.000000` | `-0.000000` | `1.000000` | `B` | `A` | `1.414214` | `true` |
| `SAME_KEY_COS_1_0` | `EXACT_COMPETING_BINDING_SLOT` | `0.707107` | `0.707107` | `0.707107` | `CONTESTED_SET_{A,B}` | `CONTESTED_SET_{A,B}` | `0.000000` | `false` |
| `SIMILAR_KEY_COS_0_75` | `AM0_OUTER_PRODUCT` | `1.250000` | `0.800000` | `0.600000` | `A` | `A` | `0.000000` | `false` |
| `SIMILAR_KEY_COS_0_75` | `AM1_GLOBAL_DECAY_0_25` | `1.060660` | `0.707107` | `0.707107` | `TIE_BLENDED` | `A` | `0.312500` | `true` |
| `SIMILAR_KEY_COS_0_75` | `AM2_DELTA_OVERWRITE_1_0` | `0.868278` | `0.503871` | `0.863779` | `B` | `A` | `0.937500` | `true` |
| `SIMILAR_KEY_COS_0_75` | `AM2_DELTA_INTERP_0_5` | `0.810695` | `0.886585` | `0.462566` | `A` | `A` | `0.218750` | `false` |
| `SIMILAR_KEY_COS_0_75` | `AM3_RELIABILITY_GATED_A95_B05` | `0.924042` | `0.999176` | `0.040583` | `A` | `A` | `0.044531` | `false` |
| `SIMILAR_KEY_COS_0_75` | `AM4_ERASURE_ONLY_UNAUTH` | `0.437500` | `1.000000` | `-0.000000` | `A` | `ERASED_ZERO` | `0.437500` | `true` |
| `SIMILAR_KEY_COS_0_75` | `AM4_ERASE_AND_AUTH_WRITE` | `0.868278` | `0.503871` | `0.863779` | `B` | `A` | `0.937500` | `true` |
| `SIMILAR_KEY_COS_0_75` | `EXACT_COMPETING_BINDING_SLOT` | `0.707107` | `0.707107` | `0.707107` | `CONTESTED_SET_{A,B}` | `CONTESTED_SET_{A,B}` | `0.000000` | `false` |
