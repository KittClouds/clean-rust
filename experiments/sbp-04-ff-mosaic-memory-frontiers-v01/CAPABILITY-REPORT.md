# Capability Report (`sbp-04-ff-mosaic-memory-frontiers-v01`)

**Disposition:** `INDEPENDENT_EXPLORATORY_RESEARCH` (`Qualification: HOLD`)

1. **All-In Content-Memory Frontier (`Stage A`):**
   - Under complete byte accounting (`codebook + address + payload + metadata + indexing`), different representations dominate distinct budget/workload cells (`M1`): `A4_dense_int8_lowrank` (`800 B`: `0.5996` Zipf at `1,024 B`), `A6_hybrid_25_75` (`1,712 B`: `0.6983–0.7750` at `2,048 B`), `A5_dense_dual` (`2,704–3,376 B` persistent / `6,800–7,472 B` peak: `0.9242` Zipf `K=28` & `0.9712` high-collision at `4,096 B`), and `sparse_LRU`/`LFU`/`hybrid_50_50` (`0.9958–1.0000` at `4,096–16,384 B`).
2. **Conservative Authority Compression (`Stage B`):**
   - At equal bytes (`12 B` for `N=128, b/N=0.25`) and clean identities, `GroupOR` achieved `0.8614` valid-old recovery (`p=0.05`) and `0.5045` (`p=0.20`) at `0.0000` stale return vs `FixedSlots` (`0.2514 / 0.2490`), holding `0.9476` even at `p=0.50` under clustered bursts.
3. **Version-Safe Representational Migration (`Stage C`):**
   - `M6_full_contract_migration` (`652 B`, `+36 B` over `S2 616 B`) reached **`0.0000` stale, `0.0000` lossy corruption, `0.0000` wrong-ID bind, and `1.0000` rollback safety** across all 15 lifecycle/TOCTOU/interrupted scenarios.
4. **Economical Anchoring (`Stage D`):**
   - `D4_int8_quantized_anchors_2048B` matched `3,840 B` `A4` drift reduction (`0.1758 -> 0.1037`, `-41.0%`) inside `2,048 B` by trading `2` auxiliary content slots (`0.1400` legit target error).
