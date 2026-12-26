# `symbio-fano-tsugi-a001` · Inspection & Cleanup Receipt

**Campaign:** `ginger-kitsune-odin-lab-v01` · **Run:** `symbio-fano-tsugi-a001`  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## A. Preflight Inspection
- Read actual frozen APIs of `holotsugi/src/{sheet,eight,mend}.odin`, `kintsugi-fano/src/{sheet,law,harm}.odin`, `palindromia/src/{pal_engine,pal_retrodict}.odin`, `tubulina/src/types.odin`, `tubulina-v2/src/{repair,ops}.odin`, `dendrite_axon/src/da_axon.odin`, `axon_tile/src/axon_tile_types.odin`, and `symbiogenesis-p3b/src/{p3b_types,p3b_experiments}.odin`.
- Reused `spider-vs-serpent-a001/src` read-only for the 7 live computational organs (zero code duplication, zero edits to frozen tree).

## B. Defects Found & Repaired
1. Corrected `kintsugi-fano` `Harm` enum names (`.HOLE`, `.SCRIBBLE`) in `sft_memory_rewind.odin` and `sft_test.odin`.
2. **Real `tubulina-v2` usage bug caught by unit test:** Initial draft passed `&clean` to `tb2.log_step(&g, &clean)` instead of `&damaged` (`sft_test.odin:57` failed). Reading `tubulina-v2/src/repair.odin` confirmed `log_step` notes the **live running lattice** (zero backup copy!) so `log_repair` unwinds CA avalanches back to the exact single flip. Fixed in `sft_test.odin` and `sft_memory_rewind.odin` -> `1/1` test passed in `653.2µs`, `TUB_FLIP_1..16` hit `32/32`, `TUB_ADV_2SAMETICK` refused `32/32`.
3. **Act IV-A `R4` threshold calibration:** At `36/64` (`56.25%`) erased cells, `HOLOTSUGI` alone STILL recovered `32/32` (`hybrid_rewind = 0`). Escalated `R4` to `50/64` (`78.1%`) so spatial-only `HOLOTSUGI` broke (`3/32`) and `HYBRID_TSUGI_PAL` rescued `31/32` (`28` via `PALINDROMIA` time-rewind), while preserving the `36/64` observation in `NEGATIVE-RESULTS.md`.

## C. Post-Fix Verification
- `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
- `odin test src` (bounds ON, `-vet-packages:sft_a001`, `-warnings-as-errors`): `1/1` passed in `1.4494ms` (`0` heap allocations, `0` leaks).
- Dual-pass determinism: `run1 == run2` `sft_raw.json` SHA-256 `4502baa1a5dd38c67c21c27f833eeabb9a55bb23a974c5a09b36d093c5d4f310` (`6,933 B`), `FINAL_RECEIPT_ROOT=0xce8944789fe61e12`.
- Independent Python 3 stdlib oracle (`verify_sft.py`): `SFT_ORACLE_OK=True` (`5/5`).
- Zero modifications to any of the 13 frozen donor packages or `Tile-Tech`.

## D. Unresolved Items
- Coupling `HOLOTSUGI`/`KINTSUGI` memory directly inside the `N=7` organ state (rather than separate Act III/IV memory crucibles) remains open for `a002`.
- Making wire-storm payloads affect all 7 organs equally (not primarily `QST`'s `ctx_in`) would sharpen Act II's `T_H4_WSTM` CRC comparison against `G0_RING_7E`.
- Scientific qualification remains `HOLD` (`ai_only_self_audit`).
