# Project ÆON · `AEON-FORGE-a002` — Negative Results, Refutations, Caveats & Audit Fixes

- **Status:** `proposed` / **`HOLD`** (AI-only self-audit; honest disclosure log)

## 1. Refuted & Mixed Predeclared Bets

1. **`AF2-Bet-06` — `FALSIFIED` (`A9` Persistent Echoes Lost to Slot-Matched & Reset Controls):**
   - `A9` (7 persistent Echoes) beat 2-slot `A8` (`152/192` vs `144/192`, `+71,390.0` saved, `excl0=True`), proving a **slot-capacity advantage only**.
   - `A9` **lost** to slot-matched unified `A8_7slot` (`152` vs `160`, `-59,186.1` cost, `excl0=True`) and **lost** to reset-history `A9_reset` (`152` vs `168`, `-94,584.8` cost, `excl0=True`). Persistent histories caused negative transfer across the abrupt `stationary_temporal -> abrupt_shift_boolean` shift.
2. **`AF2-Bet-05` — `BOUNDED_MIXED` (`A7` Contextual Cost Overhead):**
   - Locked `A7` won verified coverage over `A5` (`+8`), `A7_scalar_ctrl` (`+8`), and `A7_shuffled_ctrl` (`+17` Odin, `+14` Python), winning `abrupt_shift_boolean` (`24/32` vs `16/32`).
   - However, locked `A7` paid **`+51,273.6` higher mean cost** than `A5`/`A7_scalar_ctrl` (`excl0=True`) in Odin (`+33,193.1` in Python) due to root-op-keyed state expansion plus `slot % 6` blind trials. Removing blind trials in the separate hillclimb (`HC2_InnerWeb_ScanOnly`) cut cost by `-543,128` (`3,763,576`, beating `A5` on both coverage and cost).
3. **`A6` (Paired Reverse Jester Remove) Lost to `A5`:**
   - Zero coverage gain (`160` vs `160`) and **`-11,365.0` higher cost** (`excl0=True`) on both Python and Odin due to unrecovered remove-trial spend.
4. **Static `A3_dev` Beat Every Locked Adaptive Arm on Cost:**
   - `A3_dev` (`168/192`, `3,303,688`) outperformed locked `A4`, `A5`, `A6`, `A7`, `A8`, `A9`, and `A9_reset` on `c_v1`, `c_v2`, and `c_v3`. Only the separate hillclimb `HC1_HybridEcho_3P4R` (`168/192`, `3,233,320`) beat `A3_dev` (`-70,368`).
5. **`HC0_DevGentleWake` Negative Hillclimb:**
   - Scored `144/192` (`4,962,712`), worse than `A3_dev`, `A4`, and `A5` because suppressing decay without scheduled wakeup stalled recovery on `sleeping_specialist_return`.

## 2. Genuine Bugs & Theoretical Catches Surfaced During Execution

1. **Single-Trace `(7/8)^30` False Certification (`AF2-G3` Caught Live!):**
   - On the first Python tournament pass with `1` training trace (`30` valid bits), `fa_carry_out` collided with `A | (B & C)` and `(A & B) | (B & C)` (`(7/8)^30 = 1.8%` per stream), yielding `vf = 1..2` on `A0`–`A4` and `A7`–`A9`.
   - Switching all acceptance arms to **3 independent 32-bit training traces (`90` valid bits)** eliminated collisions completely (`0 / 3,072` `vf` across all `16` acceptance arms in both Python and Odin), while `DIAG_defective_masked_shift` remained unsound (`vf = 4` Py, `vf = 2` Odin).
2. **`CONST_1` Terminal Cost-0 Expansion Discovery (`AF2-G4`):**
   - When `CONST_1` is a `cost 0` terminal (not a `w_core=4` op), `XOR(XOR(A, B), 1)` costs `8` (not `12`), `NAND` costs `8` (not `12`), and `OR` on atoms costs `12` (not `20`). Consequently `M_EQ = 9` was strictly dominated on `eq_ab` under exact pop-time minimum-cost expansion (`unit1_wins = 0/3`, `qstep_wins = 2/3`: `M_L1X(6<8)` & `M_D2(6<8)`).
3. **Audit-Time Fixes Applied & Rebuilt Cleanly:**
   - `af2_tournament.py`: Added missing `OP_ATOM = 0` to `A7_shuffled_ctrl` shuffle map.
   - `af2_oracle.odin`: Fixed `apply_tt(0x9/0x7/0x1, 0, 0, 0xF)` bit-0 test (`& 1 == 1`, since 4-bit mask returns `0xF`).
   - `af2_search.odin`: Added `pop_time_win: bool` so exact minimum-cost dominance tests pop buckets before declaring `WIN` while keeping Python-matched generation-time early exit for `A0`–`A9`.
   - `af2_forensic.odin`: Fixed `perm_r*_10k` counters to check `ok && evals <= 10000` (preventing budget-capped timeouts returning `10000` from inflating `perm_r2_cf_10k` / `perm_r3_cf_10k` to `720`). Rebuilt cleanly (`432` / `0`).
   - `af2_crucible.odin`: Corrected `AF2-Bet-05` evidence string to report both `+8/+8/+17` Odin and `+8/+8/+14` Python.
4. **Python vs Odin `A0..A2` Height-Mode Variance:**
   - Cost-mode arms (`A2_bridge`..`A9_reset`) replicated Python vs Odin to `< 0.01%` (exact matches on `A2_bridge`, `A3_flat`, `A3_dev`, `A8`). Height-mode `A0..A2` differed (`144/192` Odin vs `136/152/160` Py) due to `SplitMix64` vs `MT19937` stream/permutation differences.
5. **Scope Stop:** `a002` stops strictly before deployment, scientific qualification, Arc C, or any follow-on commission. `scientific_qualification` stays **`HOLD`**.
