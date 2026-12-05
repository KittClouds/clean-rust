# Frozen Experimental Design (`sbp-04-ff-mosaic-memory-frontiers-v01`)

**Freeze Timing:** Locked BEFORE executing Stage A–D evaluations.

## 1. Disjoint Generator Families & Seed Schedule (Beyond Seed-Only Splits)
- **`DEV_TUNE_FAM` (seeds `[1001, 1002, 1003]`):** Used exclusively if calibrating Stage C migration tolerances or Stage B Bloom `k`; uses sub-Gaussian Rademacher projections and `K=14` distractors (structurally distinct geometry).
- **`EVAL_PRIMARY_FAM` (5 seeds `[1101, 1202, 1303, 1404, 1505] x 24 = 120` paired episodes per primary cell):** Uses Haar-random orthogonal QR subspaces, skewed Zipf/nonuniform access frequencies, correlated directional noise bursts, and independent evaluation splits — never touched for parameter tuning.

## 2. Primary Suites
- **Stage 0:** Reversed arm order tested directly on **actual Stage A & Stage B comparison functions** (`DenseG02`, `SparseLRU`, `DenseDual`, `GroupOR`, `MonotoneBloom`, `Bitmap`), plus immutable stream SHA-256 and forbidden oracle `AttributeError` probes, PLUS `HISTORICAL-SCIENTIFIC-ADDENDUM.md` reconciling `note_0809159051ac4f8f`.
- **Stage A (`All-In Content Budgets`):** `B in {1024, 2048, 4096, 8192, 16384}` bytes, including codebook bytes, address bytes, metadata, alignment, and separate peak temp bytes across 9 comparators (`no_memory`, `sparse_LRU`, `sparse_LFU`, `dense_delta`, `dense_dual`, `dense_lowrank_int8`, `hybrid_25_75`, `hybrid_50_50`, `exact_public_key_diag`) over both uniform & Zipf nonuniform queries and noisy/colliding/categorical+continuous targets.
- **Stage B (`Authority Compression`):** Exact `N=8` full 256-state check + scaled `N in {32, 128, 512}`, `b/N in {0.125, 0.25, 0.5, 1.0}`, `p in {0.01, 0.05, 0.20, 0.50, 0.80}`, crossing `independent` vs `clustered` vs `hot_item_burst` vs `saturation` vs `noisy_identity`, across all 9 mechanisms (`exact_bitmap`, `fixed_slots`, `sparse_list_overflow_safe`, `group_OR`, `monotone_Bloom`, `write_through_ver`, `watermark`, `always_unknown`, `optimistic_no_auth`).
- **Stage C (`Representational Migration`):** All 15 lifecycle/hazard checks (`promotion`, `extraction`, `eviction`, `delayed`, `retraction`, `reissue`, `hist_query`, `drift`, `reassign`, `alias`, `lossy_flush`, `interrupted`, `failed_precond`, `pressure_demote`, `TOCTOU`) across 8 comparators (including `S2_version_write_through 616 B`!) + 6 component ablations (`N = 120` episodes).
- **Stage D (`Bounded Anchor Pilot`):** Matched-total-byte (`2,048 B` and `4,096 B`) test charging forgone content slots when adding anchors: `no_anchor`, `EMA`, `periodic_reset`, `frozen_A4`, `int8_quantized_anchor`, `lowrank_proj_anchor`, plus `obsolete_anchor` & `revoked_anchor` counterexamples.
