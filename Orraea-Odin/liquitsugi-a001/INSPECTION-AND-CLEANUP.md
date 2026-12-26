# `LIQUITSUGI-A001` (Tile `#100`) — Inspection & Cleanup Receipt

## What Was Inspected
- **Frozen Live Donors (all 5 trees SHA-256 verified identical before and after execution):**
  - `liquid_transducer-a003/src` (`4` files): `6f747b60286aa43c0f1b111ebbbac00c17c56480c6dbc6f94ababece6b0b6bbc`
  - `paladin/src` (`8` files): `672b00cc0b780d78df0f43ee0ba97f4710867d5289687198296300b9d99e119e`
  - `quantsugi-a001/src` (`5` files): `c2e620ac0598c4e94fba9a2b55c34f196e6568dbd853d62380a33dc62e58963c`
  - `quantsugi-a002/src` (`3` files): `1b3fdbefa4ddc207a7c6cbc3ac9ed59e3b04b8966155f98b9b921b176754fff5`
  - `kintsugi-fano/src` (`4` files): `8e11481d0d8964c043910a8a276a5d7348a6bd450043ec9a6425db3183a1c57d`
- **Own Implementation (`src/lk_types.odin`, `lk_shelter.odin`, `lk_engine.odin`, `lk_test.odin`, `cli/main.odin`, `verify_liquitsugi.py`):**
  - Verified live donor calls to `lst.lst_decay`, `lst.lst_clamp`, `lst.lst_armor` (wrapping live `pal.lattice_stabilize_8d`), `qk1.gf16_code_init`, `qk1.qk_fano_draw`, `qk1.qk_fano_sound`, `qk1.fano_cell_of`, `qk1.fano_family_of`, `qk2.qk2_build_fano_chromatic_schedule`, and `qk2.qk2_fano_heal`.
  - Verified static hygiene (`0` float types, `0` `do`, `0` `/` or `%` in `src/*.odin`), `2/2` unit tests (`8.84 ms`, `0` leaks, bounds ON, strict `-vet-packages:liquitsugi -warnings-as-errors`), dual-pass determinism SHA-256 `c888eb8bbef277f201acf0281a85d4d39ef6c2e5306952b21614daa536b58fbb`, and Python 3 oracle `LIQUITSUGI_ORACLE_OK=True`.

## Defects Discovered & Repaired During Implementation
1. **Build collection & frozen transitive `do` (`build_and_run.ps1`):** Frozen transitive `mnemosyne-bc01` required `-collection:kitsune=...` and used `do`; switched build script to `-vet-packages:liquitsugi` + `-collection:kitsune=...` while keeping strict zero-`do` check in `verify_liquitsugi.py`.
2. **Whole-sheet melt false positive on localized `4×4` edit after prior glitches (`lk_engine.odin`):** Initial `abrupt_ok` combined `consec_wrong >= 16` with `lk_cells_in_doubt(c, 1) >= 32`, allowing stale `susp == 1` cells from earlier transient scratches to trip a whole-sheet melt during a `16`-cell handle edit. Replaced with an exact distinct-cell streak bitset `streak_mask` / `streak_cnt` (`int(c.streak_cnt) >= LK_BROAD = 32` — strictly impossible for a `16`-cell edit and `< 10^-11` under `20%` random noise), while requiring `susp >= 2` consistent repeat doubt for gradual melts.
3. **Unexercised quarantine path in `LK-2` (`cli/main.odin`, `verify_liquitsugi.py`):** Self-review caught `wake_a_prime_quarantined_on_wake == 0` because the strided `32`-tick probe happened to miss the `16`-cell handle (`E[hits] = 0.5`). Updated `LK-2` to visit 2 handle cells during the 32-tick probe window and enforced `wake_a_prime_quarantined_on_wake >= 2` in the Python oracle -> verified `quar = 2` on wake and `16/16` gold seams exact.

## Remaining Open / Unresolved Limitations
- `mu_q16` adaptation clamps at `16` when abruptly jumping into `15%–25%` noise due to `quiet := (c.slow == 0)` (honestly documented in `NEGATIVE-RESULTS.md`).
- Hot/cold struct separation (separating the `410 KiB` journal snapshot buffer from hot `Lk_Canvas`) left for `a002`.
