# Discovery Ledger (`sbp-04-ff-mosaic-memory-frontiers-v01`)

1. **All-In Persistent Budget Accounting Shifts Entire Content Frontier (`Stage A`):**
   - Counting `400 B` (`K=20`) / `560 B` (`K=28`) quantized codebook + identity/index metadata makes `A3_dense_delta_fp32` (`1,424 B`) & `A5_dense_dual_solver` (`2,704 B` persistent / `6,800 B` peak) `INFEASIBLE` at `1,024 B`.
   - The `1,024 B` regime is won by **`A4_dense_int8_lowrank` (`800 B`: `0.3517` uniform, `0.5996` Zipf)**; `2,048 B` is won by **`A6_hybrid_25_75` (`1,712 B`: `0.6983` uniform, `0.7750` Zipf)**; `4,096 B` separates by regime (`A1_sparse_LRU` `0.9958` on `W1 K=20` vs `A5_dense_dual_solver` `0.9242` on `W2 K=28` & `0.9712` on `W3_high_collision`, though `A5` needs `6,800–7,472 B` peak working RAM!).
   - Sparse hits `1.0000` only when all active items fit (`4,096 B` for `K=20`; `8,192 B` for `K=28`).
2. **Grouped OR & Monotone Bloom Beat Fixed Slots Below Exact Crossover `p*` (`Stage B`):**
   - Analytical `p* = 1 - (b/N)^(1/(m-1))` (`0.370039` at `N=8, b=2, m=4`) verified both exhaustively (`256` states) and at `N=128` (`b/N=0.25, 12 B`): `GroupOR` recovers **`0.8614`** at `p=0.05` and **`0.5045`** at `p=0.20` (`Bloom: 0.6777 / 0.4605`) vs `FixedSlots 0.2514 / 0.2490` at `0.0000` stale return. Under clustered runs, `GroupOR` holds **`0.9476`** even at `p=0.50` (`0.7728` at `p=0.80`)!
3. **Full-Contract Migration (`652 B`, `+36 B` Over `M3 616 B`) Eliminates Lossy & Precondition Hazards (`Stage C`):**
   - `M3_version_write_through` (`616 B`) keeps `0.0000` stale and `1.0000` avail, yet fails `11_lossy_backing_flush` (`1.0000` lossy corruption). Adding reconstruction quality checks + identity epoch checks + invalidation fences (`M6`, `652 B`) drives stale (`0.0`), lossy (`0.0`), and wrong-ID (`0.0`) cleanly to zero.
4. **Quantized `int8` Anchors Match Full `A4` Inside `2,048 B`, Whereas Low-Rank SVD Backfires (`Stage D`):**
   - `D4_int8_quantized_anchors_2048B` achieves **`0.1037` (`-41.0%` vs `D0 0.1758`)** while displacing `2` auxiliary content slots (`aux_ret = 0.00`); `D5_lowrank4` worsens drift to **`0.2167`** (`+23.3%`).
