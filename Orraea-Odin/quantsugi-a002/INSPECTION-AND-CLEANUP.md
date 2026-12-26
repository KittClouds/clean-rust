# `QUANTSUGI-A002` — Inspection & Cleanup Receipt

## What Was Inspected
- **Frozen Predecessors & Live Donors (all 5 trees SHA-256 verified identical before and after):**
  - `quantsugi-a001/src` (`5` files): `c2e620ac0598c4e94fba9a2b55c34f196e6568dbd853d62380a33dc62e58963c` (`4/4` regression green)
  - `walshveil/src` (`12` files): `f66390ee74667dbd827bff7a1ce52995d187605d2bbb0eb8a0157f64a28eef0f`
  - `kintsugi/src` (`7` files): `aedb7e4acdb121908cc54ee6d458c0438fd15901cc4a0a9381305791f175bcc1`
  - `kintsugi-fano/src` (`4` files): `8e11481d0d8964c043910a8a276a5d7348a6bd450043ec9a6425db3183a1c57d`
  - `qst/src` (`8` files): `a67d25416b17f0c4cc10f0c1550cb183306059392efd2960529ad70e9ed27510`
- **Own Implementation (`src/qk2_chromatic.odin`, `src/qk2_fano_member.odin`, `src/qk2_test.odin`, `cli/main.odin`, `verify_quantsugi_a002.py`):**
  - Verified live calls to `walshveil` (`graph_link`, `graph_color(.DSATUR)`, `color_recolor`, `coloring_clashes`, `schedule_from_coloring`, `labels_rank`) and live inherited `quantsugi-a001` (`Gf16_Code`, `gf16_triad_codeword`, `wave_grover_amplify_target`, `qk_morph_heal`, `fano_cell_of`) with zero duplication.
  - Verified static hygiene (`0` float types, `0` `do`, `0` `/` or `%` operators in `src/*.odin`), `3/3` tests (`1.00 s`, `0` leaks, bounds ON, strict `-vet -warnings-as-errors`), dual-pass determinism SHA-256 `5282d7363de3ac08d0d51e2fc9db44490f86814365488ce8f6bda5d2378c83af`, and Python 3 oracle `QUANTSUGI_A002_ORACLE_OK=True`.

## Defects Discovered & Repaired During Implementation
1. **Separate 4-bit nibble 4-member tie blowup (`qk2_fano_member.odin`):** Decoding `lo` and `hi` nibbles independently suffered a `~98%` spurious 4-member tie rate (`1/16` per nibble across `31` wrong triads), causing `713` false whole-cell erasures on `COLOURS_ONLY`. Replacing it with **joint 8-bit byte `decode_byte_family`** (`1/256` per byte) cut spurious ties drastically AND accelerated `50 × 10×10 SCRIBBLE` by `1.18×` vs. `a001`.
2. **Forged 4-member coalition self-confirmation on `17×17..20×20` `BLANK`/`FOREIGN`/`SHIFTED` (`qk2_fano_member.odin`):** Allowing uncertified `agree == 4` coalitions to emit `-1` during whole-cell doubt let `4` cells inside a valid-codeword patch (`BLANK`/`FOREIGN`/`SHIFTED`) confirm themselves and trick `member_doubt` into overwriting `3` clean exterior cells (`0/8` at `17×17..20×20`). Tightening `qk2_fano_whole_doubt` so ONLY certified families (`agree >= 5` or `agree == alive >= 3`) confirm `-1`, probing `bar = 7` first for full-cell patches, and reserving `member_doubt` (with cross-family cell-scar tie-breaking) for `d7 == 0` partial-cell regimes lifted `8×8..20×20` across all 6 harm types to **`432 / 432 (100.0%)`**.
3. **Format specifier typo (`cli/main.odin`):** Caught `{s}` -> `%s` before first compile.

## Remaining Open / Unresolved Limitations
- `21 × 21` full-cell `SCRIBBLE`/`STAMP` cliff (`0/8` vs. classic `8/8`) and `24×24..32×32` `COLOURS_ONLY` `d = 5` `4`-vs-`4` tie ceiling.
- `13.0×` CPU overhead vs. raw XOR on dense `10×10` damage.
- `SEAT[0..6]` square-hole geometric floor at `21 × 21`.
