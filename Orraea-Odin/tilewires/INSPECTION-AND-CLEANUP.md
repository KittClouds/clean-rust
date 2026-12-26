# `tilewires-a001` — Inspection and Cleanup Receipt

- **Date:** 2026-12-25
- **Scope:** `C:\code land\clean-rust\Orraea-Odin\tilewires\`, `C:\code land\clean-rust\Orraea-Odin\Tile-Tech\` (`tiles.json`, `INDEX.md`, 4 new non-destructive NTFS junctions)
- **Frozen donor check:** Zero edits to `dendrite_axon`, `axon_tile`, `tubulina`, `tubulina-v2`, `cap-frozen`, `walshveil`, `holo`, `qst`, `holotsugi`, `palindromia`, `physis`, `catbox`, `meiosis-a001`, `morphogen-evo`, `morphogen-evo-a002`, or any prior experiment tree.

## 1. What was inspected

- `tilewires/src/*.odin` static arithmetic/hygiene scan (0 floats, 0 `do`, 0 `/`, 0 `%`).
- `tilewires/src/tw_axon.odin`, `tw_tubulina.odin`, `tw_endpoint.odin`, `tw_chip.odin`, `tw_test.odin`, `cli/main.odin`, `oracles/verify_tilewires.py`, `build.ps1`.
- Frozen `tubulina/src/instability.odin` and `tubulina/src/motors.odin` to confirm `Tip.tip_len`, `Command.deploy_tau_quiesce`, and `motor_step_steric_tasep` semantics.
- `Tile-Tech/tiles.json` and `Tile-Tech/INDEX.md` counts and quantum classifications.

## 2. Defects discovered

1. `tw_chain` symbol collision between `tw_axon.odin` and `tw_chip.odin`.
2. `TileChip` (`290,176 B`) placed on stack in `tw_test.odin` and `cli/main.odin`.
3. Unused variable `tb2_step_clean` in `tw_test.odin`.
4. `tw_tub_step` measured `prev_active - now_active` instead of `now_detached - prev_detached`, conflating tip cargo delivery with strand detachment.
5. `tw_test.odin` and `cli/main.odin` placed the test `KINESIN` motor at `tip_len - 1`, causing delivery on the catastrophe tick before tip shrinkage.
6. `cli/main.odin` emitted an unescaped `{` inside `fmt.sbprintf`, corrupting `seam_checks` JSON.

## 3. What was repaired, removed, or consolidated

1. Renamed hash helper in `tw_axon.odin` to `tw_hash_chain` and updated call sites in `tw_chip.odin` and `cli/main.odin`.
2. Replaced stack `TileChip` declarations with a single reusable `new(TileChip)` / `defer free(chip)` in `tw_test.odin` and `cli/main.odin`.
3. Deleted unused `tb2_step_clean` in `tw_test.odin`.
4. Updated `tw_tub_step` in `tw_tubulina.odin` to accumulate `now_detached - prev_detached` from `tb.track_tally(&tc.track).detached`.
5. Adjusted test motor placement to `int(tc.tip.tip_len) - 3` (after growing to `tip_len = 8`) in both `tw_test.odin` and `cli/main.odin`.
6. Split the literal `{` and `}` in `cli/main.odin` into `fmt.sbprint` calls.

## 4. What mathematics or interfaces changed

- Public hash helper renamed: `tw_chain` → `tw_hash_chain` (avoids colliding with the netlist DSL `tw_chain`).
- `tw_tub_step` detachment counter now strictly reflects `Motor_State.CARGO_DETACHED` transitions.
- No changes to `Axon_Packet_64` (`64 B`), `TileWires_Receipt_64` (`64 B`), DRC rules, or any frozen donor interface.

## 5. Experiments / checks rerun

- Full `build.ps1` pipeline rerun after fixes:
  - `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
  - `odin test src`: `3/3` passed in `392.7µs` (memory tracking enabled, `0` leaks, `0` bad frees)
  - `odin build cli`: clean with `-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`
  - Dual-pass determinism: `run1 == run2` SHA-256 `d9036435dee4c2a946f064fa28336ef1fc02a2a4157cf4a39231e689eb371789`
  - Python 3 stdlib oracle: `TW_ORACLE_OK=True`, `failed=[]` (`6/6`)

## 6. What remains unresolved

- Underlying donor trees still retain their original frozen seams (by policy; fixes live in `tilewires`).
- Only `8` tiles ship `Axon_Endpoint` adapters; `TW_MAX_NODES = 16`.
- `Tile-Tech` junction count grew by `4` (`091..094`); `holotsugi` and `qst-v3` remain unjunctioned donors, and `meiosis-a001` / `morphogen-evo*` remain frozen per prior directive.
- Qualification remains `HOLD` (`ai_only_self_audit`).
