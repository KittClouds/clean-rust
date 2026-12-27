# `perfect-cell-glasswing-a001` · INSPECTION AND CLEANUP

- **Standing:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Package:** `Orraea-Odin/perfect-cell-glasswing-a001/`
- **Run Command:** `build.ps1` (`STATIC_SCAN float_hits=0 do_hits=0`)
- **Dual-Run Determinism:** `DUAL_RUN_IDENTICAL=True` · SHA-256 `63FC191027857E7FA15B8CA21AA642B346F98FF9E417F0238A04F27F3A5B1CBE`
- **Output Artifact:** `C:\orraea-odin-target\perfect-cell-glasswing-a001\run1.txt`

## 1. Real Donor Bindings (Zero Edits to Frozen Packages)
| Donor | Exact Symbols Imported |
|---|---|
| `perfect-cell-a001/src` | `pc_xorshift64`, `pc_next_luz_decoy`, `pc_popcnt16`, `pc_permille` |
| `glasswing-phoenix-a001/src` | `PHX_WingV3`, `phx_w3_reset`, `phx_w3_step`, `PHX_Poly_Escalator_V3`, `phx_pe3_reset`, `phx_pe3_step` |
| `glasswing-tempest-a002/src` | `GW_Two_Speed_Cusum`, `gw_tsc_init`, `gw_tsc_step`, `GW_L` |

## 2. Defect Caught & Preserved During Self-Audit
- **Shared-RNG `W6_NULL` Leak (accidental PRNG crack!):** In the first draft, `W6_NULL_CTRL` drew `target = pc_xorshift64(rng) & 3` immediately after drawing `extra14 = pc_xorshift64(rng) & 0x3FFF` into bits `10..23` of `x24`. Because `xorshift64` is GF(2)-linear, bits 0–1 of the next state depend on `<= 6` bits of the previous state's low 14 bits — and **`PHX_Poly_Escalator_V3` (`SupportLut6`) blindly cracked `xorshift64` to `1000 pm` (100.0%)!**
- **Repair:** Split `W6_NULL_CTRL` onto an independent `null_rng` (now `245–252 pm` across all four agents) and preserved the accidental discovery cleanly as `W7_PRNGLK` (`245/265` for `PC_NATIVE` vs **`1000` late for `GW_POLY_V3` and `SWELL_HYB`**).

## 3. Verified Results
- **Arena 1 (`SWELL_HYB` = Perfect Cell fast membrane → escalates to live `PHX_Poly_Escalator_V3` only when Stage-1 & Stage-2 fail):**
  - `W0_CLEAN`: `1000 / 1000` (`esc=0/4` — zero Glasswing cost on easy worlds)
  - `W1_JNTXOR`: `1000 / 1000` (`esc=0/4`)
  - `W3_MAJ5`: **`981 / 1000`** (`esc=4/4` — vs `PC_NATIVE` `317 / 313`)
  - `W4_SKEWLTF`: **`895 / 1000`** (`esc=4/4` — vs `PC_NATIVE` `258 / 249` and `GW_WING_V3` `521 / 457`)
  - `W5_ABA`: **`960 / 1000`** (`esc=0/4`, A-return `814` — vs `GW_POLY_V3` `227 / 0` which locks permanently at `phase==4`!)
  - `W6_NULL`: `249 / 252` (clean negative control)
  - `W7_PRNGLK`: **`587 / 1000`** (`esc=4/4` — cracks `xorshift64` blindly!)
- **Arena 2 (`GW_Two_Speed_Cusum` vs Perfect Cell's `err_streak >= 3`):**
  - `S1_ABRUPT`: `977 / 1000` with `16` reprobes (`16/16` fast lane = `1.0`/seed) vs `PC_STREAK` `965 / 1000` with `38` reprobes.
  - `S2_GRAD_RAMP`: **`862 / 1000` with `26` reprobes (`21` slow lane, `14.2×` fewer reprobes!)** vs `PC_STREAK` `815 / 999` with `370` reprobes.

## 4. Honest Limits & Unresolved Items
1. **`W2_3XOR` wall (`241–251 pm` across all 4):** Pure 3-way parity (`ch1 ^ ch2 ^ ch3`) has zero 1st-order and zero 2nd-order marginals, so `PC_NATIVE` and `GW_POLY_V3` (which seeds from `M1`) stay at chance. `GW_WING_V3` triggered `T3` (`t3=4/4`) but did not converge within `1,536` ticks on replicated 2-bit targets.
2. **`S0_STAT_NOISE` calibration:** `GW_2SPD_CUS` had `41` false reprobes vs `10` for `PC_STREAK` (`856` vs `884`) because `we = 10` per miss was not retuned for 1-bit error variance.
3. **Library registration:** Pending (not yet registered).
