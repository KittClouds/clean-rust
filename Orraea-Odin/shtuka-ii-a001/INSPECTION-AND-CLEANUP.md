# INSPECTION-AND-CLEANUP — `shtuka-ii-a001`

**Standing:** `proposed` · **`HOLD`** · Review: `ai_only_self_audit` · Novelty: `unassessed`

## What Was Inspected

- **All prior packages untouched:** `harmonia*`, `palindromia*`, `morphogenesis-relevance-a002`, `chiralia-a001`, `elitzur-a001`, `ferryman`, `prismatic`.
- **Stage S01 (`lean/S01_Foundations.lean`):** Written in pure zero-import Lean 4 core. Dispatch to `orraenix_lean` returned `BUSY: this computer is short of memory right now` on 3 attempts (`6.27 GB` free on host). Sandbox was NOT bypassed; Stage S01 is explicitly reported as **`PENDING_LEAN_VERDICT` (NOT proved yet)**.
- **Stage S04 sole-representation check:** Verified `Sole_Pal_Fossil` contains ONLY `{valid: bool, horizon: u32, evolved: pal.Planes}` (`<= 48 B`), zero plaintext `Expr3`, and 1-bit tamper in `evolved` fails CRC (`test_sole_palindromia_fossil_no_shadow_exact_roundtrip`).
- **Stage S05 complete $2^3$ factorial:** All 8 combinations over `{Vein, Chiralia, Elitzur}` executed cleanly across 22 real house tiles × 4 sieges (`704` battles) with `0` gel drift, `0` backscatter, and exact `1,000,000` ppm Elitzur conservation.

## Defects Discovered & Repaired

1. **Odin loop variable order bug in `run_s02_observatory` (`for pi, pop in perms`):** Caught immediately by `verify_shtuka.py` (`IndexError` on `pnames[3]` and spurious `IDENTICAL` on `pop=0`). Fixed to `for pop, pi in perms`; all 9 rows verified across `DISJOINT`, `PARTIAL_OVERLAP`, and `IDENTICAL`.

## Verification Executed

- **Static scan (`src/*.odin`):** `STATIC_SCAN_HITS=0`.
- **Unit tests (`tests/shtuka_test.odin`):** `4/4` pass (`16.1 ms`, `0` leaks).
- **Full S02–S05 run (`cli/main.odin`):** exit `0` (`4.2 s` on `8` threads).
- **Dual-run determinism:** `DUAL_RUN_PARITY_FILES=5 MISMATCHES=0`.
- **Independent Python oracle (`oracles/verify_shtuka.py`):** `SHTUKA_II_A001_ORACLE_OK=true`.

## Remaining Unresolved Limits

1. **Stage S01 Lean 4 verdict is PENDING** (`orraenix_lean` returned `BUSY: short of memory` at `6.27 GB` free RAM). Must be re-dispatched when host RAM clears before claiming any theorem `proved`.
2. Stage S02/S03 operate on an exact 4-bit (`Fin 16`) universe; `5/47` canonical maps alias on the 8 even training inputs (`TRAIN_MASK = 0x5555`).
3. In Stage S05, `001_E` rides `SOFT_BUS` underneath Elitzur (so `001_E` is really `Elitzur + Soft`, not Elitzur carrying packets alone), and `111_VCE` proved strictly dominated by 2-way `011_CE` (`Chiralia + Elitzur`) under these 4 sieges.
4. No independent human adjudication (`HOLD`).
