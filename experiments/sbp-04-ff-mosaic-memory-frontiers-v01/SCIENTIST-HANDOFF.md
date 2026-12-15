# Scientist Handoff (`SBP-04 · FF-Mosaic: The Architecture of Remembering`)

- **Campaign:** `sbp-04-ff-mosaic-memory-frontiers-v01` (`INDEPENDENT_EXPLORATORY_RESEARCH`, `Qualification: HOLD`)
- **Parent:** `research:run:sbp-03:firefly5:20261202T0045Z` (verified `7/7` parent anchors untouched across `SBP-00..SBP-03`).
- **Stage 0 & Addendum:** Verified reversed order on actual Stage A/B engines (`0.037 s`), 7-field `AttributeError` oracle guard, and delivered [HISTORICAL-SCIENTIFIC-ADDENDUM.md](file:///C:/code%20land/clean-rust/experiments/sbp-04-ff-mosaic-memory-frontiers-v01/HISTORICAL-SCIENTIFIC-ADDENDUM.md).

---

## Direct Answers to All 23 Section 17 Scientist Handoff Questions

1. **Did the previous dense/sparse/hybrid crossover survive complete accounting?**
   Partially, with sharp boundary shifts ([CONTENT-MEMORY-FRONTIER.md](file:///C:/code%20land/clean-rust/experiments/sbp-04-ff-mosaic-memory-frontiers-v01/CONTENT-MEMORY-FRONTIER.md)): counting `400 B` (`K=20`) / `560 B` (`K=28`) quantized codebook makes `float32` `dense_delta` (`1,424 B`) & `dense_dual` (`2,704 B`) `INFEASIBLE` at `1,024 B`, shifting `1,024 B` leadership to `A4_dense_int8_lowrank` (`800 B`: `0.5996` Zipf / `0.3517` uniform), `2,048 B` to `A6_hybrid_25_75` (`0.6983` uniform / `0.7750` Zipf), and `>= 4,096 B` (`W1`) to simple `sparse_LRU`/`LFU` (`0.9958`).
2. **How did the stronger dense-dual comparator alter the frontier?**
   At `4,096 B` (`W2_zipf_hot_k28` & `W3_high_collision`), `A5_dense_dual_solver` (`3,376 B` / `2,704 B` persistent) reached `0.9242` and `0.9712`, erasing hybrid's persistent advantage (`0.8081`, `0.8438`) — at the explicit cost of `6,800–7,472 B` peak working scratch (`temp_solver_bytes = 4,096 B`).
3. **Which memory responsibilities consumed the largest resources?**
   Categorical `codebook_decoder` (`400–560 B` quantized, `1,280+ B` fp32), dual-solver stored address matrices (`1,280–1,792 B`) + `4,096 B` solver scratch, and replay/anchor snapshots (`384–2,176 B`); authority bitmaps/groups were comparatively tiny (`10–16 B` for `N=128`).
4. **Which resources were shareable across responsibilities?**
   `K_est` key estimates serve Content addressing (`Stage A`), Migration epoch matching (`Stage C`), and Anchor replay (`Stage D`), and the shared quantized codebook serves all arms on categorical decoding — whereas authority fences (`GroupOR`/watermarks/tombstones) must NOT be overloaded/cleared when cache payloads evict.
5. **When did authority compression outperform exact individual tracking?**
   In `Stage B` (`N=128, b/N=0.25, 12 B`), `GroupOR` (`0.8614` at `p=0.05`, `0.5045` at `p=0.20`, `Bloom: 0.6777 / 0.4605`) beat `FixedSlots` (`0.2514 / 0.2490`) at `0.0000` stale return below crossover `p* = 0.37004`, and dominated across `p = 0.01..0.80` (`0.9476` at `p=0.50`) under clustered bursts.
6. **Did the analytical grouped-invalidation crossover predict the measurements?**
   Yes: `p* = 1 - (b/N)^(1/(m-1)) = 0.370039` (`N=8, b=2, m=4`) matched exhaustive `2^8=256` truth and `N=128` measurements (`GroupOR` beats `FixedSlots` cleanly at `p=0.20` and drops below `0.2501` at `p=0.50`: `0.1196`).
7. **How did correlated supersession change the frontier?**
   Clustering supersessions into 8-key bursts kept unaffected blocks unflagged, boosting `GroupOR` at `p=0.50` from `0.1196` (independent) to **`0.9476`** and extending its superiority even to `p=0.80` (`0.7728` vs `0.2341`).
8. **What happened during authority-summary saturation?**
   At high `p >= 0.50`, `GroupOR` coverage dropped toward `0`, `Bloom` saturated (`bloom_saturated_frac -> 1.0`), and overflow-safe `SparseList` (`12 B`) overflowed on `100%` of episodes at `p >= 0.20`, safely falling back to `0.0000` recovery (`UNKNOWN`) with zero stale returns.
9. **Could compressed authority remain sound under imperfect identity?**
   **No:** Under cross-group key aliasing (`rho=0.95`, `sigma_id=0.24`, `id_acc=0.9130`), wrong-group inserts/reads broke soundness and produced **`0.0109`** stale-current returns (`CE #8`).
10. **Which information must survive payload eviction?**
    Monotonic `version_watermark` + explicit `tombstone`/invalidation `fence` + active `identity_epoch` (not necessarily the payload itself if explicit `UNKNOWN_SUPERSEDED` is acceptable).
11. **Could an obsolete backing representation be safely retired?**
    Only after its invalidation fence (`watermark` / `GroupOR` bit / retired source flag) persists OR the obsolete backing payload itself is overwritten/purged; clearing a fence upon fast-cache eviction immediately resurrects stale state (`M1: 0.4000`, `M2: 0.2667` stale).
12. **Could information migrate without losing identity?**
    Yes when migration checks identity epoch & alias margin (`M6` `wrong_id = 0.0000` vs `Abl_1_no_identity_precond = 0.1333` across `09_reassignment` and `10_alias`).
13. **Could it migrate without losing authority?**
    Yes when version preconditions & invalidation fences travel atomically with migration (`M6` `stale = 0.0000` vs `Abl_2_no_version_precond = 0.2000`).
14. **Could it migrate without introducing unacceptable reconstruction error?**
    Yes only if `recon_tol` is enforced *before* retiring the clean sparse copy (`M6` `lossy = 0.0000` vs `M3_version_write_through = 0.0667` / `1.0000` on `11_lossy_backing_flush`).
15. **Which migration preconditions were causally necessary?**
    Ablations (`Stage C`) proved: `identity_precond` blocks `0.1333` reassignment/alias errors; `version_precond` blocks `0.2000` delayed/TOCTOU stale exposure; `recon_quality_check` blocks `1.0000` lossy flush corruption; invalidation fences protect interrupted/retracted intermediate reads.
16. **Did version-aware write-through remain competitive?**
    Yes on zero stale (`0.0000`) and immediate availability (`1.0000`) at `616 B`, yet failed `11_lossy_backing_flush` (`1.0000` lossy) due to lacking pre-write reconstruction checks (`M6` fixes it at `+36 B`).
17. **What was the cost of safe migration?**
    `M6_full_contract_migration` added `+276 B` over bare write-back (`376 -> 652 B`, or `+36 B` over `S2 616 B`) plus refusing `6.67%` lossy transitions (`valid_avail 0.9333` vs `1.0000`) to hold `0.0000` across all three error modes.
18. **Could compressed anchors preserve useful temporal stability?**
    **Asymmetric result (`Stage D`):** `D4_int8_quantized_anchors_2048B` preserved full `A4` stability (`0.1758 -> 0.1037`, `-41.0%`, `legit_tgt2 = 0.1400`) inside `2,048 B`; low-rank SVD (`D5_lowrank4_1920B`) **failed**, worsening drift (`0.2167`)!
19. **What memory responsibilities were displaced by retained anchors?**
    Inside a strict `2,048 B` ceiling, `D4_int8` (`384 B` anchor store) displaced **`2` auxiliary content cache slots**, crashing auxiliary content retention from `1.00` (`D0`) down to **`0.00`**.
20. **Which proposed mechanisms were unnecessary?**
    Rank-4 projected anchors (`D5`), brute periodic reset (`D2`: `3.7195` drift blowup), EMA smoothing (`D1`: `0.9086` key-2 tracking failure), four physically separate modules (logical separation suffices), and heavy hybrids where simple `sparse_LRU` fits `100%` (`W1 4,096 B`).
21. **Which hypotheses survived or failed?**
    - `M1`, `M2`, `M3`: **Supported** cleanly within scoped regimes/crossover bounds.
    - `M4`: **Partially supported** (`int8` succeeds at content displacement cost; rank-4 SVD fails).
    - `M5` (adaptive allocation): **Reserved / unexecuted**.
22. **What unexpected computational phenomena emerged?**
    (a) Cross-group identity aliasing breaks compressed membership `0`-stale guarantees (`0.0109` stale at `sigma=0.24`); (b) low-rank SVD anchors inject systematic regression (`0.2167 > 0.1758`); (c) `M3_version_write_through` (`616 B`) is vulnerable specifically on overloaded lossy destinations (`11_lossy_backing_flush`).
23. **What should FIREFLY investigate next?**
    Candidate-set ambiguous group invalidation (`multi-slot OR` to restore zero stale under uncertain identity) and bounded adaptive budget allocation (`M5`) strictly gated under separate owner authorization.
