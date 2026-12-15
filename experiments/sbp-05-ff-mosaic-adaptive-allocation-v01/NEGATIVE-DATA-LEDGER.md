# Negative Data Ledger (`SBP-05`)

1. **Stationary overhead (`CE1`):** `C03 ARC (256B)` and `C08 (192B)` lose slightly in `L_T` to oracle fixed baseline on pure stationary `W01_stationary_uniform` (`C08 = 12.43` vs `C09 = 6.97`).
2. **`GroupOR` cumulative saturation (`CE14`):** `A04` bitvector saturation climbs from `0.5257` (`T=100`) to `0.6536` (`T=500`).
3. **Un-gated version write-back (`M4`, `400 B`):** Fails lossless payload integrity (`corrupt_rate = 0.0444`).
4. **`AN3` Task-Weighted SVD defeated by `AN4` direct snapshots at matched `2,048 B` when `k=2` (`CE19`), and degrades orthogonal novel directions (`CE20`).**
5. **`CFG_7_DENSE_DUAL_GROUP_OR` inadmissible at `1x peak <= 4,096 B` (`CE4`).**
