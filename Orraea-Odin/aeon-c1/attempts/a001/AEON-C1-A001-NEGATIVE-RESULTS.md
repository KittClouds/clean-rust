# Project ÆON `C1-00`–`C1-04` (`aeon-c1-a001`) — Negative Results, Ceilings & Caveats

- **Status:** `proposed` / **`HOLD`** (AI-only self-audit; honest disclosure log)

## 1. Empirical Trade-Offs & Regime Ceilings

1. **2-Bit-Flip Noise Ceiling (`AE1-G3` exploration bonus, `L=93`):**
   - While 1-bit-flip Majority-Residue Folding achieves `0 / 6,530` failures (vs `6,530 / 6,530` for exact `min_period`), injecting **2** deterministic bit-flips with `max_mismatch = 2` yields **`hillclimb_noise2_majority_fails = 94 / 6,530` (`1.44%`)** failures.
2. **Pure Drifting & Pure Stationary Cold-Page Tax (`AE1-G6` Exp 3):**
   - **`B_Drift8` (all 8 rooms drift every revisit):** `M6_ColdPaged_M5_80B` scores **`40,448`**, honestly **trailing** hot `M5_Proc_Only_64B` (`61,440`) and `M6_Hot_4Slot_96B` (`58,880`) because every drift triggers both a `-4` stale hit and a `C_page = 6` cold page load.
   - **`A_Stat8` (all 8 rooms stationary):** `M6_ColdPaged_M5_80B` scores **`211,968`**, trailing pure `M3_Laws_Only_64B` (`215,040`) by exactly `3,072` (`64 seeds × 8 rooms × C_page 6` initial cold loads).
   - Cold-Paged `M5` wins specifically under **mixed / non-stationary betrayal** (`C_Mixed44`, `D_PinBetrayalR3`) and the 4-environment grand total (`564,608`).
3. **`3_Full_Coward100` Backoff Latency (`AE1-G2`):**
   - `Sentinel_VFuture` scores **`26,329`** on `3_Full_Coward100`, slightly **below** `Sentinel_Stop4` (`28,305`), because `Sentinel_VFuture` backs off its audit cadence (`16 -> 28 -> 40`) during the clean `0..59` window and therefore notices the abrupt ep-60 Coward transition later (though it uses far fewer audits: `1,448` vs `2,327`, and dominates `2_OneSided_Coward80`, `5_Delayed_Coward`, and the 5-regime grand total).
4. **Consequential Compression Destroys Reconstruction Fidelity (`AE1-G6` Exp 4):**
   - `Consequential_1Bit` has **worse** Hamming error (`1,613,032` vs `1,409,969`) than `Reconstructive_8Bit` by design; its advantage is purely survival/utility (`0` vs `2,093` cliff deaths, `486,884` vs `281,770` net).
5. **Contained `ENV0` Fragile Breaks During Exploration (`AE1-G4`):**
   - In Joint `IDTC`, `idtc_window_misses == 0` and `idtc_cliff_deaths == 0`, while **`idtc_fragile_breaks == 64`** (`1` per seed in `ENV0` while probing `wait=2` inside the `CONTAIN_WAIT | CONTAIN_FRAGILE` sandbox when `DECAY_EYE` is fragile; billed at `-4` each). Uncontained Law II admission still cleanly returns `.Refuse_Uncertified_Instrument` with `0` misses and `0` breaks.
6. **Baseline `IDTC` `PI_T_X8 = 0` Clarification (`AE1-G4`):**
   - In `src/ae_stillness.odin`, the Joint `IDTC` baseline tracks and reports `idtc_wait_ticks_billed = 18,962` with `PI_T_X8 :: i64(0)`; non-zero `pi_t` deduction (`pi_t = 1.5`, i.e., `pi_t_x8 = 12`) is exercised in the `240`-ep Scarcity Shock (`AE1-G5`).
7. **`Sentinel_VFuture` vs `Sentinel_Stop4` Switch Threshold (`AE1-G2`):**
   - `Sentinel_VFuture` switches on `fp_caught >= 1` while `Sentinel_Stop4` switches on `fp_caught >= 2` (and stops permanently after `clean_run >= 4`), as parameterized in `src/ae_sentinel.odin`.
8. **Non-Oracle Boundary & Scope (`AE-Bet-08`, `BOUNDED_MIXED`):**
   - Unexercised future Keystones absent from `R1-A` `H_t` score `Delta_R1A == 0` without peeking.
   - Stations `C1-00`–`C1-04` do not yet cover `C1-06` primitive-language Eye invention or Camp II developmental transplantation (`C2-01`–`C2-09`).
   - `ae_cold_h_verify` checks dormant state preservation (`dormant == 1 && dormant_state == 1`) and pinned `GVR` / `cold_m5_handle` integrity across process restart; full live runtime scheduling after `pi_t` clears is modeled in `AE1-G5`, not an end-to-end multi-episode daemon.

## 2. Pre-Seal Bring-Up Fixes (Resolved Before Final Build)

1. `Orraea-Odin/aeon-c1/cli_a001/main.odin`: Replaced literal `{` and `}` inside `fmt.sbprintf` (lines 214–215) with `ws(&rb, ...)` so JSON emits cleanly without Odin format-brace parsing errors.
2. `Orraea-Odin/aeon-c1/src/ae_memory.odin`: Replaced an invalid inline block expression at line 207 with two standard Odin statements (`dv, _, _, _ := ...; deltas[m] = bv - dv`).
3. No edits were made to any frozen sibling package, `cbwa-v2`, `mnemosyne-bc01`, `orraea-eyes`, `rust/`, `rust-native/`, or `systems/`.
