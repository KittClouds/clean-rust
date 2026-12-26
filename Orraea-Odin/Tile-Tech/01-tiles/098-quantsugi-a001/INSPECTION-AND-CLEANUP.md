# `QUANTSUGI-A001` — Inspection & Cleanup Receipt

## What Was Inspected
- **Frozen Donors (SHA-256 verified identical before and after execution; zero modifications):**
  - `kintsugi/src` (`7` files): `aedb7e4acdb121908cc54ee6d458c0438fd15901cc4a0a9381305791f175bcc1`
  - `kintsugi-fano/src` (`4` files): `8e11481d0d8964c043910a8a276a5d7348a6bd450043ec9a6425db3183a1c57d`
  - `qst/src` (`8` files): `a67d25416b17f0c4cc10f0c1550cb183306059392efd2960529ad70e9ed27510`
  - `qst/v2` (`3` files): `f8d478e8be612fbe1d170eae9e9d4eb6ce3bb0eb8d81bed838a446bd8fccfc5a`
- **Own Implementation (`src/qk_types.odin`, `qk_gf16.odin`, `qk_morph.odin`, `qk_fano.odin`, `qk_test.odin`, `cli/main.odin`, `verify_quantsugi.py`):**
  - Verified live calls to `qst.phase_kick_zi`, `qst.grover_diffuse_zi`, `qst.grover_diffuse_mean_zi`, `qst.gcd2_shrink_zi`, `qst.norm_and_peak_zi`, `qst.max_abs_amp_zi`, `qst.seal` (zero fake wrappers).
  - Verified static hygiene scan (`0` float types, `0` `do`, `0` `/` or `%` operators in `src/*.odin`).
  - Verified `4/4` unit tests (`3.18 s`, bounds ON, strict `-vet -warnings-as-errors`, `0` memory leaks), dual-pass determinism SHA-256 `219db105ae1fbe94433c5ee47deb9622b262787312673ae20a032c79da22a307`, and independent Python 3 oracle (`QUANTSUGI_ORACLE_OK=True`).

## Defects Discovered & Repaired During Implementation
1. **Cryostasis `doubt` parity defect (`qk_fano.odin`):** Initial draft skipped `-1` confirmation subtraction on clean families when `cryo_skip = true`, which would diverge from eager mode. Fixed so clean families skip the 35-triad decoder while still recording `-1` confirmation -> verified **`0` bit-diff** (`engine_b_bit_exact_parity = true`).
2. **Premature `Pass 0` `mend` before `doubt` (`qk_fano.odin`):** Running `mend` before `doubt` partially healed 2-error families inside `12×12+` wrong patches and weakened corrupted cells' `+7` consensus signature (`0/8` full-cell harms at `12×12`). Removing premature `Pass 0` and adding unique 4-member MDS coalition confirmation during `doubt` lifted full-cell healing from `11×11` to **`40/40 (100%)` through `18×18`** and **`37/40` at `19×19..20×20`**, while preserving `4,200/4,200` identical-delta healing.
3. **Schrödinger world beacon collision (`qk_test.odin`, `cli/main.odin`):** Initial period-8 outer tapestry reused beacon states `12..15` across all 4 worlds, causing Engine A to honestly refuse collapse (`65/1,024`). Reserving states `12..15` strictly for the 4 unique world beacons and using non-periodic `0..11` tapestries (`12^3 = 1,728 > 1,024`) yielded clean `OPEN_SUPERPOSED` with no cue (`64` crystal, `960` superposed) and `4/4` `1,024/1,024` exact collapse from a single distant cue.
4. **Windows stack overflow & JSON brace escaping (`cli/main.odin`):** Heap-allocated large `Q_Morph_Atlas`/`Q_Morph_Sheet` structs with `defer free`, removed 2 unused draft helper functions (`make_ambiguous_channel_picture`, `make_dual_track_ambiguous_picture`), switched `make_bowl_picture` to actual frozen `kint.FOUND[3]` (`BOWL6`), and escaped `{{`/`}}` in `fmt.sbprintf`.

## Remaining Open / Unresolved Limitations
- `COLOURS_ONLY` vs. full-cell doubt tradeoff at `14×14..20×20` (documented honestly in `NEGATIVE-RESULTS.md`; member-level doubt is a clean `a002` upgrade).
- `21×21` wrong-patch cliff and `SEAT[0..6]` `22×22` 5-erasure geometric floor.
- `14.7×` CPU overhead vs. raw XOR on dense `10×10` scribbles (vs. `37.9×` Cryostasis speedup on sparse faults).
