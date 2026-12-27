# `perfect-cell-twintsugi-a001` · INSPECTION AND CLEANUP

- **Standing:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Package:** `Orraea-Odin/perfect-cell-twintsugi-a001/`
- **Run Command:** `build.ps1` (`STATIC_SCAN float_hits=0 do_hits=0`)
- **Dual-Run Determinism:** `DUAL_RUN_IDENTICAL=True` · SHA-256 `C525DB36D0D11A48C61253CCDEBFA60799EE3C66FC95FD6DF48636A10E0E4A23`
- **Output Artifact:** `C:\orraea-odin-target\perfect-cell-twintsugi-a001\run1.txt`

## 1. Real Donor Bindings (Zero Edits to Frozen Packages)
| Donor | Exact Symbols Imported |
|---|---|
| `perfect-cell-a001/src` | `PC_Nucleus`, `pc_nucleus_write`, `pc_nucleus_read_and_scrub`, `pc_xorshift64`, `pc_next_luz_decoy`, `pc_popcnt16`, `pc_permille`, `pc_q8_mul` |
| `twintsugi-beam-a001/src` | `TwinTsugi_1B`, `TwinTsugi_Array_Cell`, `TwinTsugi_Sheet_8`, `tt1_encode`, `tt1_heal`, `tt1_observe`, `tta_encode`, `tta_heal`, `tt_sheet_init`, `tt_sheet_read_and_mend`, `tt_sheet_observe` |

Note: `joint_law` and `world_step` are copied from private helpers in `perfect-cell-a001/src/pc_engine.odin`, with two added stress regimes (`R13_COS_2BIT`, `R14_GLITCH_STORM`).

## 2. Actual Struct Sizes (`size_of`)
- `BARE_1B`: `1 B`
- `TMR_24B` (`pc.PC_Nucleus`): `32 B` (3 × `u64` + `u32` `scrub_fixes` + 4 B padding)
- `TT1B_1B` (`tt.TwinTsugi_1B`): `1 B` (`32×` smaller than `PC_Nucleus`)
- `TT_ARR_1B` (`tt.TwinTsugi_Array_Cell`): `1 B` (`32×` smaller than `PC_Nucleus`)
- `TT_SHEET_8B` (`tt.TwinTsugi_Sheet_8`): `9 B` (`3.56×` smaller than `PC_Nucleus`)

## 3. Verified Headline Results (16 seeds × 256 ticks, eval ticks 32..255)
- **Controls pass:** `R11_B02` (`255–256 pm`), `R12_NULL` (`248–250 pm`).
- **1-bit cosmic rays (`R10_COS_1B`):**
  - `BARE_1B`: `420 pm` (`1,219` silent corruptions)
  - `TMR_24B` (`32 B`): `965 pm`, `late = 1000`, `1,024` fixes, `0` silent corruptions
  - `TT1B_1B` (`1 B`): `965 pm`, `late = 1000`, `1,024` heals, `0` silent corruptions
  - `TT_ARR_1B` (`1 B`): `965 pm`, `late = 1000`, `1,024` heals, `0` silent corruptions
  - `TT_SHEET_8B` (`9 B`): `965 pm`, `late = 1000`, `3,072` heals, `0` silent corruptions
- **2-bit burst cosmic rays (`R13_COS_2B`):**
  - `BARE_1B`: `405 pm` (`675` silent corruptions)
  - `TMR_24B` (`32 B`): `438 pm` (`1,328` silent corruptions — 2-copy same-bit flip defeats 3-way TMR)
  - `TT1B_1B` (`1 B`): `347 pm` (`406` caught as 2-bit contested, `1,281` silent corruptions)
  - `TT_ARR_1B` (`1 B`): `415 pm` (`3,070` caught as 2-bit contested — exact SEC-DED detection, no neighbor to mend from)
  - `TT_SHEET_8B` (`9 B`): **`989 pm`, `late = 1000`**, `2,048` 1-bit healed + `2,048` 2-bit caught + `2,048` mended from clean neighbor majority, **`0` silent corruptions**, `16` welds
- **Adaptive regimes (`R6..R9`) — Liquitsugi 2-bit melt thermostat active on `TT1B_1B` / `TT_SHEET_8B`:**
  - `R6_POISON`: `834` vs `768` (`+66 pm`)
  - `R7_SHIFT`: `898` vs `847` (`+51 pm`)
  - `R8_SWAP`: `827` vs `667` (`+160 pm`)
  - `R9_JNTXOR`: `690` vs `579` (`+111 pm`)

## 4. Adversarial Self-Audit & Honest Boundaries
1. **`R14_GLITCH_STORM` inversion explained:** With `melt=ON`, `TT1B_1B`/`TT_SHEET_8B` hit `755 pm` (`late = 779`) vs `849 pm` (`late = 998`) with `melt=OFF`. This is **not** a coding bug: `ch0` has a 2-tick glitch every 12 ticks while `ch3` is a clean twin of `xl`. `melt=ON` intentionally rides out the 2-tick glitches on `ch0` (taking the 2/12 hit), whereas `melt=OFF` abandons `ch0` on the glitch and happens to land on clean `ch3`.
2. **`R13_COS_2B` fault model boundary:** On `TT_SHEET_8B`, each burst corrupted 2 cells with 2-bit flips and 2 cells with 1-bit flips (leaving 4 clean + 2 healed = 6/8 clean majority). If `>= 6/8` cells simultaneously suffer 2-bit bursts, neighbor quorum `< 3` cannot mend.
3. **`TT1B_1B` 3-bit ceiling:** `encode_mode3` maps `{1,2}` (`pair 3`) to state `7`, so it solved `R9_JNTXOR` cleanly — it did NOT test the dropped pairs `{0,3}`, `{1,3}`, `{2,3}`.
4. **Build flag note:** `-disallow-do` is enforced on `perfect-cell-twintsugi-a001/src/pct.odin` via static scan (`do_hits=0`), but omitted from `odin build` because `twintsugi-beam-a001` transitively imports `mnemosyne-bc01` which uses `do`.
5. **Library registration:** Not yet registered (pending).
