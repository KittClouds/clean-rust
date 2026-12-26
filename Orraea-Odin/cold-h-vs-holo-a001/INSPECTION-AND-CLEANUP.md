# `cold-h-vs-holo-a001` · Inspection & Cleanup Receipt

**Campaign:** `ginger-kitsune-odin-lab-v01` · **Run:** `cold-h-vs-holo-a001`  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## A. Preflight Inspection
- Read actual frozen sources: `mnemosyne-bc01/src/{cold_h_wire,a006_unified_wire,a007_paged_v2}.odin` and `holo/src/{holo_types,holo_algebra,holo_sdm,holo_hopfield,holo_cold_h,holo_test}.odin`, plus `holo/cli_a001/main.odin`, `holo/attempts/{a001,v2}/RESULTS.md`, and `mnemosyne-bc01/README.md`.
- Discovered `A006_V2_KIND_CURVATURE`'s IEEE NaN guard (`dim in 2..64`, 8-byte slots), so we packed `256 B` (`128 B` key + `128 B` val) into `64` finite slots (`548 B` wire record) AND computed an analytical packed Cold-H wire floor (`302,008 B` at `N=1,024`) to avoid over-penalizing Cold-H for the `f64`-slot wrapper.
- Added `COLD_H_BUCKET` (bank-sorted chunks) and `CH_FUZZY` (Bloom-filtered `XNOR` scan) so Cold-H was never straw-manned on Bloom pruning or noisy queries.

## B. Defects Found & Repaired
1. Fixed `make([]hl.Holo_Vec, 32)` leak in `B5` (`ch_bench.odin`) by replacing it with a stack array `tmp_vs: [32]hl.Holo_Vec`.
2. Removed loop-accumulating `defer`s in `B4` tamper loop (`delete(buf)` and `hl.holo_hop_destroy(&hop_c)` per iteration) and removed duplicate `holo_sdm16_query` call in `B3`.
3. Fixed relative imports + `-collection:kitsune` flag for frozen `cbwa-v2`/`kitsune-trace` dependencies.
4. Fixed Odin `dev-2026-12` API updates (`os.read_entire_file(..., context.allocator)`, dropped `"contextless"` on `ch_sha256`, integer `duration_nanoseconds / 1000`).
5. Fixed `{` escaping in `cli/main.odin` `fmt.sbprintf` calls (first draft emitted `%!(MISSING CLOSE BRACE)` in `ch_raw.json`).
6. Updated `verify_ch.py` to record `sdm_ood_fp_observed={"rand":1,"adv":1,"of":128}` honestly rather than hiding it or raising `tau_sq` post hoc.

## C. Post-Fix Verification
- `STATIC_SCAN float_hits=0 do_hits=0` across all owned `src/*.odin` and `cli/*.odin`.
- `odin test src` (bounds ON, `-vet-packages:ch_vs_holo`, `-warnings-as-errors`): `2/2` passed in `4.8954ms`.
- Dual-pass determinism: `run1 == run2` `ch_raw.json` SHA-256 `7b68c3941b980c46a773847adea62943f5399a6e5a58c819784b1a5614832ba6` (`6,407 B`), `FINAL_RECEIPT_ROOT=0x1055aa8f787ee6b3`.
- Independent Python 3 stdlib oracle (`verify_ch.py`): `CH_ORACLE_OK=True` (`7/7`).
- Zero edits to `holo/`, `mnemosyne-bc01/`, `cbwa-v2/`, `epigenesis-a001/`, `meiosis-a001/`, `morphogen-evo*`, or `Tile-Tech`.

## D. Unresolved Items
- Unbuffered cold-SSD latency (`Unbuffered_No_Cache`) and `CH_FUZZY` latency were not benchmarked separately in `B7`.
- `B4` `burst_64b` vs `burst_256b` used `n=32` trials (high variance).
- Hybrid `COLD-H` + `HOLO` architecture (e.g., CRC/parity-protected `SDM16` hot cache backed by SHA-256 `COLD-H` exact archive with Bloom-pruned fuzzy fallback) remains untested.
- Scientific qualification remains `HOLD` (`ai_only_self_audit`).
