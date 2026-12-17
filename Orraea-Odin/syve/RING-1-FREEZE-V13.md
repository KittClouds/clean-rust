# OWNER FREEZE · `Orraea-Odin/syve` v1.3 (`a018`) — Ring 1 Unigram Core

- **Status:** `RING_1_ENGINEERING_FREEZE` (`proposed` / `HOLD` — locked baseline for Ring 2 composition; not production-promoted)
- **Package / Attempt:** `Orraea-Odin/syve` (`package syve`, Odin `dev-2026-12`) · `ginger-kitsune-odin-lab-v01` / `syve` / `a018`
- **Freeze Date:** `2026-12-17`

## Pinned Receipts & Digests

- **Notebook (`a018`):** `research-run-ginger-kitsune-odin-lab-v01-syve-a018` (`r-orraenix-8129d8874b7b13205cb35ac1578c6f49340a6f8372cd534bc8e03c5239f1e702`, `sha256: c4dcee79264a760c5c29b96c7e7cdccdfff0f7ba33ea73063b2571b11f062e33`)
- **Library Run Key (`a018`):** `research:run:ginger-kitsune-odin-lab-v01:syve-a018:82881f2aac4ad8a49f12`
- **Library Commit (`a018`):** `c-lib-82881f2aac4ad8a49f1267aedd8093f0317b00af353119e570976d3cba301d2d`
- **Bake-Off Receipt:** `Orraea-Odin/syve/SYVE-BAKEOFF-RECEIPT.json` (`377,523` B, `sha256: e9dc07147fd4a27e7ceaf81c9077b11394152e909b0004cab7f6d8de72ee2c34`)
- **Source Manifest:** `Orraea-Odin/syve/results/SYVE-SOURCE-MANIFEST-V01.json` (`4,180` B, `sha256: 42f179335cb16b96ae703b173987f9a551967a3537bcfa0efc7453c538864f79`)

## Locked Ring 1 Contract

1. **Frozen Config & Profiles (`DEFAULT_INDEX_CONFIG_V13`: `ib_delta=0.10, ib_c=1.0, zfspl_k0=1.0, mlm_gamma_dir=1.5, MLM_SAT_ALPHA=0.25`):**
   - **Default Fused Core:** `V13_O_LXQ_Plus` (`O_SLGD_F_Plus + MLM_QLD_sat`)
   - **High-Recall / Multi-Field Code Twin:** `V13_ZF_BXQ_Plus` (`ZF_SPL_F_Plus + MLM_QLD_sat`)
   - **Zero-Prior Pure-IB Core:** `V13_ZF_SPL_F_Plus`

2. **Verified Invariants (Do Not Regress):**
   - Zero BM25, zero neural inference, zero LLMs inside `Orraea-Odin/syve/src/`; `rust/` and `rust-native/` untouched.
   - Struct layouts locked: `Posting_Block_Header == 32 B`, `Doc_Hot == 48 B`, `Doc_Cold == 24 B`.
   - `6/6` tests pass (`-o:speed -microarch:native -vet -vet-packages:syve`, bounds checks ON, `0` leaks), `0` warm steady-state heap allocations, `2^23` `fast_log2_f32` monotonicity, `IZ0` stopword floor, `5,200`-query 13-arm bit-exact `TAAT == W-TAAT == BMW == BMM == Adaptive` parity, `3/3` fault injections caught, `90.96%` 1%-ACL block skips at 500K.
   - Real-corpus verified: beats `Opp1_BM25F_Zaragoza` on NEON S01 (`0.7759` nDCG / `#1` MRR `0.8819`), takes `#1` overall Recall@10 on Gate 4 R2.3 (`0.8220`), sweeps GEN-00 `diagnostic_ge_v02` (`W/T/L = 32/104/0`, `+0.0588`), sweeps K3-Synthetic R1–R4, and runs `1.64x–2.28x` faster than Rust `GenesisV11` at 500K.

3. **Ring 2 Composition Rule:**
   - Treat `Orraea-Odin/syve` v1.3 (`a018`) as immutable Ring 1 bedrock.
   - Ring 2 builds *on top of* `syve` via its reserved sockets (`Term_Meta.max_impact`, `Query_Term.q_weight`, `Query_Term.group_id`, `Scorer_Workspace.group_max`, `Scorer_Workspace.group_stamp`) without mutating Ring 1 scoring math or breaking `a018` regression parity.
