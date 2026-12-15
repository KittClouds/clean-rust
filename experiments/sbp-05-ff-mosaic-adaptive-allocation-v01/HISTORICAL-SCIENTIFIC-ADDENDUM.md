# Historical Scientific Addendum (`SBP-04` -> `SBP-05` Reconciliation)

Bounded 10-point reconciliation of `sbp-04-ff-mosaic-memory-frontiers-v01` prior to executing `SBP-05` Stages A–D. Parent artifacts remain unmodified.

1. **Low-Rank Int8 (`A4`) Categorical vs. Joint vs. Continuous vs. Abstain Separation (`W1`/`W2` at `1,024 B`):**
   - In `W1_uniform` at `1,024 B`, `A4_dense_int8_lowrank` recorded `cat_acc = 0.351667`, `cont_recon_err = 1.013459`, `joint_acc = 0.280833`, `unknown_rate = 0.0000`.
   - In `W2_zipf_hot_k28` at `1,024 B`, `A4_dense_int8_lowrank` recorded `cat_acc = 0.599583`, `cont_recon_err = 0.714994`, `joint_acc = 0.569167`, `unknown_rate = 0.0000`.
   - Meanwhile `A1_sparse_LRU` at `1,024 B` withheld uncached keys (`W1 unknown_rate = 0.7971`, `W2 unknown_rate = 0.5835`), giving exact match on cached items (`cat_acc = joint_acc`) but high abstain rates. `SBP-05` reports all metrics uncollapsed.

2. **`W2` Exact Footprint of `A4` (`960 B` Persistent / `1,216 B` Peak, NOT `800 B`):**
   - `W1` used `400 B` codebook (`persistent = 800 B`, `peak = 1056 B`).
   - `W2` stored `560 B` codebook (`persistent = 960 B`, `peak = 1216 B`), confirming exact byte separation across dense payload/codebook allocations.

3. **Matched-Byte Bloom Summary Accounting:**
   - Bloom filters carry hash-seed/salting/parameter headers (`8 B` header + bit array bytes, e.g. `12 B` for 32-bit filter or `9 B..12 B` across `N=32..128` at `16..64` bits) alongside fixed-byte sparse lists; `SBP-05` verifies all summary and sparse-list byte tables directly via `.nbytes`.

4. **Nonmonotonic `GroupOR` Coverage Under `clustered_runs` (`p = 0.20 -> 0.50 -> 0.80`):**
   - Observed `N=32, b/N=0.25` clustered `GroupOR` conditional recovery: `p=0.05`: `0.869902`, `p=0.20`: `0.751897`, `p=0.50`: `0.825009`.
   - Source inspection of `sbp-04/src/stage_b_authority.py` showed `c_prob = min(0.95, p * 2.5)` and cluster activation `in_c = p / max(1e-6, c_prob)`.
   - At `p = 0.50`, `c_prob` caps at `0.95`, so only `in_c = 0.50 / 0.95 = 0.5263` of clusters receive invalidations while `47.37%` stay completely untouched; since `50%` of keys are valid, almost all valid keys (`0.4737 / 0.50 = 0.9474`) reside cleanly in untouched groups, explaining why `p = 0.50` exceeded both `p = 0.20` (`in_c = 0.40`, `c_prob = 0.50`) and `p = 0.80` (`c_prob = 0.95`, `in_c = 0.8421`).

5. **`W3_high_collision` at `8,192 B`: Sparse Merge (`A1 = 0.8446`) vs. Direct Slot Hybrid (`A7 = 1.0000`):**
   - `A1_sparse_LRU`: `cat_acc = 0.844583`, `cont_recon_err = 0.215624`, `joint_acc = 0.844583`.
   - `A7_hybrid_50_50`: `cat_acc = 1.000000`, `cont_recon_err = 0.000000`, `joint_acc = 1.000000`.
   - Source inspection of `sbp-04/src/stage_a_content.py` confirmed `A1_sparse_LRU` checks `cos >= 0.72` and merge-overwrites colliding keys (corrupting `0.88`-correlated high-collision pairs), whereas `A7_hybrid_50_50` stores distinct slot IDs directly.

6. **Stage C Migration Safeguard Ablations (`Abl_4`, `Abl_5`, `Abl_6` Zeroes in Aggregate `n=120` vs. `CE7`):**
   - In `SBP-04` overall `n=120`, `Abl_4_no_invalidation_fence`, `Abl_5_no_source_retirement`, and `Abl_6_no_prot_readout_check` showed `stale_any_rate = 0.0`, `wrong_id_rate = 0.0` because their triggering conditions were tested only in `CE7` / single-scenario probes, not triggered inside the main 3-scenario migration mix.
   - `SBP-05 Stage B` expands the suite to **9 lifecycle scenarios** so every single ablation AND joint ablations visibly separate on live lifecycle traces.

7. **Cross-Group Alias Fixture Provenance Clarification:**
   - The cross-group alias failure fixture in `SBP-04` is classified as a deterministic `DEV`/synthetic boundary fixture (non-EVAL), isolated from `EVAL_PRIMARY_FAM` in `SBP-05 Stage A`.

8. **Anchor Budget Clarification (`D3 = 3,840 B` Overbudget vs. Missing `4,096 B` Baseline & Anchor Revocation):**
   - `SBP-04 Stage D` compared `D4_int8_quantized_anchors_2048B` (`2,048 B`, `prot_drift = 0.103675`) against `D3_frozen_A4_3840B_overbudget` (`3,840 B`, `fits_2048 = False`) and showed `CE13` isolated stale-anchor conflict (`0.0000 -> 1.5254`).
   - `SBP-05 Stage D` compares all methods at **matched `2,048 B` AND matched `4,096 B`**, charging basis, scales, scratch, and explicit revocation.

9. **Dynamic Allocation Readiness Gap:**
   - `SBP-04` measured stationary single-mode capabilities; it did not include stateful transitions, switching break-even `H* = C/g`, thrashing, or empirical policy regret `R_T`. `SBP-05 Stage C` remedies this end-to-end.

10. **Runtime `.nbytes` Verification:**
   - Verified in `INSTRUMENT-ISOLATION-RECEIPTS.json` across `int8`, `float32`, `float64`, `uint8`, and scratch buffers for all 8 `C2` configurations.
