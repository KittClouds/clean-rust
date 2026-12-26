# `spider-vs-serpent-a001` · Inspection & Cleanup Receipt

**Campaign:** `ginger-kitsune-odin-lab-v01` · **Run:** `spider-vs-serpent-a001`  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## A. Preflight Inspection
- Inspected all 90 centralized tiles in `Tile-Tech/01-tiles/` and read live APIs of `cap-frozen/src`, `synaptogenesis-frozen/src`, `walshveil/src`, `homeostasis/src`, `holo/src`, `credit/src`, `yggdrasil/src`, and `qst-v3/src`.
- Prevented `256`-cell memorization confound in `CAP` by reading `cap_observe_online` beforehand and restricting `CAP` predictions strictly to crystallized active `Cap_Factor`s (`cap.cap_factor_eval`), never raw `Cap_Sparse_E`.
- Enforced exact symmetry & budget parity: identical `Svs_Organ` (`5,936 B`) and `Svs_Creature` (`23,792 B`) structs, identical `6` edge messages per tick, identical `(a, b, y_obs)` sequences.

## B. Defects Found & Repaired
1. Fixed `Svs_Receipt_64` explicit padding (`_pad_r: u32` + `reserved: [16]u8`) to satisfy `#assert(size_of == 64 && align_of == 64)`.
2. Removed unused `c2` local variable in `svs_creatures.odin` caught by `-vet -warnings-as-errors`.
3. Disclosed the canonical-order `CAP`-at-slot-`A` handicap against Part 1 Serpent (quantified via Part 2's `4! = 24` permutation sweep) and the flipped `H1_CHIMERA`/`H5_LOC_DRF` prediction outcomes in `NEGATIVE-RESULTS.md`.

## C. Execution & Verification
- `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
- `odin test src` (bounds ON, `-vet-packages:svs_a001`, `-warnings-as-errors`): `2/2` passed in `459.9131ms` (`0` warm allocs, `0` leaks, `0` bad frees, exact Spider permutation invariance, `6` msgs/tick).
- Dual-pass determinism: `run1 == run2` `svs_raw.json` SHA-256 `3ee534e35e1d3437655d8bd824603face38aefb7b9c784dd70a68630e77b1407` (`51,738 B`), `FINAL_RECEIPT_ROOT=0xea045c6ebc61ef89`.
- Independent Python 3 stdlib oracle (`verify_svs.py`): `SVS_ORACLE_OK=True` (`6/6`).
- Zero modifications to any frozen donor, `Tile-Tech`, `epigenesis-a001`, `cold-h-vs-holo-a001`, `meiosis-a001`, or `morphogen-evo*`.

## D. Unresolved Items
- Testing all `24` Serpent permutations on the global #1 quartet `CAP+WAL+YGG+HOL` (specifically `WAL → YGG → HOL → CAP`) remains open for `a002`.
- Testing a hybrid Spider-Serpent (e.g., peer mesh for fast basis organs feeding a slow Serpent consolidation tail) remains open.
- Scientific qualification remains `HOLD` (`ai_only_self_audit`).
