# `PHANTOMWING-A003` · Inspection & Cleanup Receipt

- **Inspected:** All 5 `src/*.odin` modules, `cli/main.odin`, `oracles/verify_pw_a003.py`, all 10 frozen `phantomwing/` donor files, and `phantomwing-a002` baseline receipt.
- **Defects discovered and repaired during hillclimb:**
  1. Initial axis-aligned `drop_masks` (`0xFFFF`, `0x3333...`) in `pw4_solve_rm2_noisy1` dropped full affine hyperplanes, lowering `RM(2,6)` column rank below `22`; replaced with 4 disjoint scrambled non-hyperplane quarter-masks (`128/128` verified in preflight, `126/128` in `C7C` under 48-bit random masks).
  2. Single poisoned pivot row propagated inconsistency across `>18` parity checks AND left `zero_half_pins == 6` across all 6 split pins; replaced `rm6.inconsistent <= 18` with the exact zero-cost algebraic trigger `zero_half_pins >= 2`.
  3. Spurious 2-pin `a | c` AND-guard fired on `sealed_neg_parity` when `(a=0,c=0,e=1)` rows were unobserved; fixed by requiring `popcnt(mask & ~g) >= 8` gated-off witness rows.
  4. Lowering `RM(2,4)` to `obs >= 12` overfit degree-3 `unseen_xor_or_and` (`402 → 333`); restored strict `exact_unique` (`obs >= k + 2 = 13`).
  5. 6-split `RM(2,5)` screening cost `~1,500+` ops on `w6_random`; added `pw4_solve_rm2_screen(..., max_inc = 2)` skipping back-substitution on non-zero defect, slashing `w6_random` bill `3,365 → 2,093` (`5.38×` cheaper than `v2`).
  6. `sealed_chain_xor` had `c2_cnt == 2` in ~25% of worlds when row `(1,1,1,d=0,e=1)` was unobserved; switched to highest-forced-support selection with skew-aware `forced >= 6` check (`227 → 267/512`, preserving `mixed = 496/512`).
- **Rerun verification:** Final build ran `4/4` Odin unit tests, dual-pass byte-identical `RUN-01 == RUN-02` (`origin_root = 0x757137fc058acd50`), `24/24` oracle PASS, `0` floats/`do`/`/`/`%`, `0` warm allocs, `0` source-tree build artifacts, and verified `10/10` `phantomwing/` + `phantomwing-a002` custody unchanged.
- **Unresolved items (explicitly documented in [`NEGATIVE-RESULTS.md`](NEGATIVE-RESULTS.md)):** C3 abstention/hits trade-off, 5-wire noisy-task gate bills (`poison`/`flip`/`random`), dense degree-3/4 non-MUX ghost-gate boundary, `4/64` Wide-64 finite-sample misses, and `d3` LRU warmup gap.
