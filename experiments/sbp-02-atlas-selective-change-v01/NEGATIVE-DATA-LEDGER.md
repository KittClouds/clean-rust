# NEGATIVE-DATA LEDGER · `SBP-02`

1. **`H01.3` Practical Superiority Margin Missed in `World C` Moderate Conditioning ($\rho=0.88, \sigma=0.20$):** `G05_reg_lam0.1` achieved `L_mean=0.1278` vs `G04_noisy=0.1717` (ratio `0.744 > 0.70` preregistered target) at the cost of raising `E_target` from `0.1257` to `0.3299` (`val_err = 0.5947`).
2. **Tikhonov Collapse on High Collinearity (`Iter1`, $\rho=0.95, \sigma=0.08$):** `Iter1_AdaptiveReg_Deadband` degraded both `E_target` (`0.0906 -> 0.7175`) and `L_collinear_key1` (`0.0921 -> 0.6013`) compared to `Iter0_G04_noisy`.
3. **100-Step Dense Drift Under Small Noise (`World D`, $\sigma=0.05$):** Even `G04_noisy` accumulated **`0.8758` drift** across 100 unrelated writes (`D5`), `G02_ordinary_delta` drifted **`1.1682`** (`D5`) and `1.1844` on alternating correlated writes (`D2`), and `G06_bounded_local_delta` suffered `0.1537` no-op error (`D4`).
4. **Overcomplete Linear Rank Saturation (`World B` $K/d=2.0$, `CE-07`):** Exact dual impossibility (`feasible=False`), while direct Hebbian readout cosine dropped to `0.5446` at $K=48, d=16$ even though nearest-key address matching remained `1.0000`.
5. **Fixed Cache Cap Limiting Hybrid at `4096 B` (`World D`):** Because `hybrid_cache_plus_dense` hard-capped cache slots at `min(4, ...)`, at `4096 B` it stayed at `0.7908` while dynamic `sparse_LRU_repaired` reached `1.0000`.
