# Negative Data Ledger (`sbp-04-ff-mosaic-memory-frontiers-v01`)

All negative outcomes, gate failures, and falsifications preserved transparently:

1. **Strict All-In `1,024 B` Renders Previously Winning `float32` Dense/Hybrid Arms `INFEASIBLE`:**
   - Once the codebook (`400 B` `int8` at `K=20` or `1,280 B` `fp32`) counts toward `B`, BOTH `A3_dense_delta_fp32` (`1,424 B`) and `A5_dense_dual_solver` (`2,704 B` persistent, `6,800 B` peak working) exceed `1,024 B`. `A5_dense_dual_solver` also remains `INFEASIBLE` at `B = 2,048 B`!
2. **`A5_dense_dual_solver` Overturns Hybrid at `B = 4,096 B` (`W2` & `W3`) While Paying `6,800–7,472 B` Peak Scratch:**
   - Under `W2_zipf_hot_k28` at `4,096 B`, `A5` (`0.9242`) outperforms both hybrids (`0.7856 / 0.8081`), breaking hybrid's general `4,096 B` frontier narrative (`Counterexample #3`) — yet fails if budgeted by peak working memory (`7,472 B > 4,096 B`).
3. **`GroupOR` Fails Below `FixedSlots` Beyond Exact Crossover `p* = 0.37004` (`Stage B`):**
   - For independent `p >= 0.50` (`N=128, b/N=0.25`), `GroupOR` drops to `0.1196 < FixedSlots 0.2501` (`Gate = False`), and `SparseList` (`12 B`) overflows `100%` of episodes at `p >= 0.20` (`0.0000` recovery).
4. **Compressed Membership Soundness Fails Under Noisy Aliasing (`Stage B`):**
   - `GroupOR` (`0.0000` stale at `sigma_id = 0.0`) exhibits nonzero `0.0109` stale returns at `sigma_id = 0.24` (`91.30%` ID acc) under cross-group alias pairs (`rho=0.95`).
5. **`M3_version_write_through` (`616 B`) Fails Quality Gate; Unabridged `M6` (`652 B`) Trades Availability:**
   - `M3` hits `1.0000` avail and `0.0000` stale yet incurs `lossy_corrupt = 1.0000` on `11_lossy_backing_flush` (`0.0667` overall); adding `recon_tol` + migration fences (`M6`) drops all error dimensions to `0.0000` at `+36 B` cost while leaving evicted items safely `UNKNOWN` (`0.9333` avail).
6. **Rank-4 Projected Anchor (`D5`, `1,920 B`) Degrades Stability Worse Than Unanchored (`Stage D`):**
   - `D5_lowrank4_proj_anchors_1920B` raised `prot_drift` from **`0.1758` (`D0`) up to `0.2167`** (`+23.3%` worse drift!) because rank truncation corrupted the off-axis anchors of unvisited keys, while displacing `1` content slot! And `D4_int8` (`2,048 B`, `0.1037` drift) displaced `2` content cache slots (`aux_content_retention = 0.00`) and broke down cleanly (`err = 0.0 -> 1.5256`) if un-retracted (`CE13`).
