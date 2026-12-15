# CAPABILITY REPORT · `SBP-02` (`DISPOSITION 1 OF 3`)

**Disposition:** `INDEPENDENT_EXPLORATORY_CAPABILITIES_ESTABLISHED` (`proposed`, CPU-only synthetic geometry)

1. **Exact Selective Revision Within Linear Binding (`World A` & `World B`):** Independently implemented `float64` SVD orthogonal-residual dual solver (`G04_clean`) matched theoretical $\|u^*\|_2 = 1/\|r_j\|_2$ within $10^{-10}$ (`E_target <= 4.6e-16`, `L_max <= 3.7e-16` up to $\rho=0.99$, `3.5714285714` at $\rho=0.96$).
2. **Sparse & Hybrid Isolation Under Imperfect Coordinates (`World C` & `Iter2`):** Under $\rho=0.88\text{--}0.95$ and relative noise $\sigma \in [0.03, 0.20]$, `G07_sparse_collision_residual`, `G08_noisy_sparse_storage`, `G09_lightweight_hybrid`, and `Iter2_HybridResCache_Deadband` achieved `0.0000` `E_target`, `0.0000` protected leakage, and `0.0000` no-op noise drift (`G03` structured exact-key comparator separated as `STRONGER_INFO_COMPARATOR`).
3. **100-Step Temporal Preservation (`World D`):** `G08_noisy_sparse_storage` maintained `0.0000` drift across 100 consecutive unrelated writes (`D5`), alternating correlated writes (`D2`), and 50 no-op queries (`D4`), whereas dense `G04_noisy` drifted `0.8758` (`D5`).
4. **Matched Full-Byte Dense vs Sparse Crossover (`World D`, `H06`):** Under matched byte budgets (`160 B/slot` vs `1,024 B` dense), `hybrid_cache_plus_dense` (`0.7633` at `1024 B`, `0.7958` at `2048 B`) outperformed both dense alone (`0.6450`, `0.6542`) and repaired sparse LRU (`0.3500`, `0.6500`), while unconstrained sparse (`4096 B`) achieved `1.0000`.
