# Reader-Exact Compression Mathematics (`Gates 04–06`)

1. **Orthogonal Reader/Null Decomposition:**
   For each host (`20261204`, `20261205`), `A in R^{10 x 256}` has exact rank `10` (`cond = 3.2265` for `04`, `3.1920` for `05`). Extracting its top `10` right singular vectors gives orthonormal `V in R^{256 x 10}` (`||V^T V - I_10|| < 1e-12`), `Pi_vis = V V^T`, `N_A = I_256 - Pi_vis`, with `||A N_A|| < 1e-11`.
2. **Exact Reconstruction Under Compressed Null Subspace `U_k` (`V^T U_k = 0`):**
   Given `p_k = V (V^T p) + U_k (U_k^T p) = V a + U_k b`:
   - `A p_k = A V a + A U_k b = A V a = A p` (`<= 3.58e-7` max FP32 query probability error on H0 across ALL `k in {0, 4, 8, 16, 29, 32, 64, 246}`).
3. **Developmental Observability (`M_dev = O_TRAIN @ N_A`) vs Acquired State `PCA` (`Gate 05–06`):**
   Using common denominator `sigma_max(O_TRAIN)` across all `584` `ALIGN_FIT` clean rank-4 trajectories:
   - `20261204`: `rank_common_1e4(O) = 231`, `rank_common_1e4(M_dev) = 221`, `eff_rank(M_dev) = 33.33` vs `eff_rank(PCA_null) = 11.74`.
   - `20261205`: `rank_common_1e4(O) = 228`, `rank_common_1e4(M_dev) = 218`, `eff_rank(M_dev) = 32.92` vs `eff_rank(PCA_null) = 11.25`.
   - On disjoint `ALIGN_CHECK` (`115` episodes), `C-PCA` captures higher `p_null` energy (`87.8%` at `k=4`, `98.2%` at `k=16`) AND lower `M_dev` developmental residual (`0.1635` at `k=4` vs `C-OBS` `0.2701`) than `C-OBS` (`65.8%` at `k=4`, `90.6%` at `k=16`), while `C-RND` captures only `1.2%` (`k=4`) and `5.9%` (`k=16`).
4. **Dormant Serialization Scope (`Gate 08`):**
   Coefficients `a (40B) + b (4k B)` plus `28B` header (`64B` with `36B` G1 frame) decode back to the `1,024 B` native `16 x 16` FP32 matrix before continuation updates resume; runtime execution still requires resident `P` (`1,024 B`) and core/reader weights (`~193,088 B`).
