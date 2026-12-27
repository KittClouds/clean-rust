# INSPECTION-AND-CLEANUP — `harmonia-last-charge-a001`

**Standing:** `proposed` · **`HOLD`** · Review: `ai_only_self_audit` · Novelty: `unassessed`

## What Was Inspected

- **18 live house tile donors untouched:** `harmonia`, `harmonia-a002`, `harmonia-invents-a001`, `harmonia-lack-a001`, `harmonia-friends-a001`, `harmonia-council-a001`, `harmonia-trio-a001`, `ferryman`, `prismatic`, `phantomwing-a003`, `phase-warper-tile`, `blastema-a002`, `cbwa-v2`, `morphogenesis-relevance-a002`, `chiralia-a001`, `elitzur-a001`, `holonomia-a001`, `anyonica-a001`, `palindromia`, `palindromia-a002`, `jester_echo_v2`, `mimesis`, `act_law-a004`.
- **Static hygiene:** `STATIC_SCAN_HITS=0` (zero floats `f16/f32/f64`, zero `do` keywords in `src/*.odin`).
- **Zero oracle leakage:** Arena 1 (`pick_blind_p2_demod`), Arena 2 (`pick_blind_quad_kernel`), and Arena 3 (`PAL_FOSSIL_RECALL`) make all selections using strictly permutation-invariant Hamming-distance/weight or `stretch[1]`/`st[4]` voice distance — never peeking at held-out judged stretches (`st[2]` / `st[5]`). All Prismatic question counts verified `<= 8`.
- **Exact physical conservation:** Verified `pal_bit_errors == 0` (`44/44`), `hol_camo_ok == 1` (`22/22`), `any_norm_ok == 1` (`22/22`), `any_shake_ok == 1` (`22/22`), `gel_ledger_err == 0` (`330/330`), `backscattered == 0` (`330/330`), `elz_prob_ppm == 1,000,000` (`330/330`), and `FLAT_CLAD delivered == 0` (`66/66`).

## Defects Discovered & Repaired

1. **Odin reserved keyword `distinct` in `lc_vibe.odin`:** Renamed to `is_distinct`.
2. **`Schedule_Mode` enum name in `chiralia-a001`:** Corrected `.CHIRAL` → `.CHIRAL_ENWS`.
3. **Chiralia sub-lattice parity port bug (caught by `lc_test.odin`!):** Initial `(15, 2)` port sat on an odd bulk plaquette (`delivered = 0`). Fixed to A-site `(15, 3) -> (15, 29)` with `max_cycles = 128`, restoring `5/5` exact FIFO crater detour with `0` backscatter.
4. **Cyclic vs acyclic nonlinear `QUAD` bijection (caught by `lc_test.odin`!):** Cyclic `y[i] = x[i] ^ (x[i-1] & x[i-2])` only inverted `127/256` states due to non-bijective collisions. Switched to exact bijective acyclic degree-2 cascade (`i >= 2`), giving `256/256` exact inversion and lifting `by lot then quadratic` to `64.6%` (`+46.62 pp`, `t = +7.65`).

## Verification Executed

- **Unit tests (`tests/lc_test.odin`):** `6/6` pass (`1.76 ms`, `0` leaks).
- **Full 5-Arena run (`cli/main.odin`, `LIVES = 2`):** `a1=132, a2=132, a3=44, a4=22, a5=330` (`55.3 s` on `8` threads).
- **Python oracle (`oracles/verify_last_charge.py`):** `HARMONIA_LAST_CHARGE_A001_ORACLE_OK=true`.
- **Dual-run determinism (`parity` vs `receipts`):** Verified via `DUAL_RUN_PARITY_TOTAL` across all 5 CSVs.

## Remaining Unresolved Limits

1. Arena 1 (`64.9%`, `69.4%`) and Arena 2 (`64.6%`, `75.5%`) use targeted blind period-2 and degree-2 transform sets rather than unbounded program search.
2. Arena 4 V3 raw 256-slot `mimesis.Box` direct-mapped cache scored `16.2%` on noisy streams (requires denoised abstraction before caching).
3. Arena 4 V1 empirical adjacency score separated `BY_LOT -> LEAK` vs `LEAK -> BY_LOT` on `16/22` tiles (`6/22` did not separate on that single statistic).
4. Arena 5 bomb outcomes are sampled deterministically from exact `elz_zeno_eval(SP_N64)` ppm distributions rather than a continuous cavity simulation.
5. No independent human review or Lean formalization (`HOLD`).
