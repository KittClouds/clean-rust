# `glasswing-tempest-a002` — Negative Results & Open Limits

- **Tag:** `Tempest` · **Disposition:** `GLASSWING_TEMPEST_A002_PARTIAL__EXPLICIT_BLOCKER` · **Qualification:** `HOLD`

1. **`GW2-G1` partial miss inside `TinyWingV5` (`abrupt_swap` `30/32 @ 3.90t`; `gradual_512_ramp` `26/32`, `settle_gate=83.06%`, `oneshot=87.35%`):**
   - Standalone CUSUM passed (`0/300` FA across `1.5M` stationary ticks on all 3 lanes, `32/32` mild `20%` ramp), and `TinyWingV5` substantially beat `a001` on `gradual_512_ramp` (`26/32` vs `10/32`; `83.06%` / `87.35%` vs `73.78%`).
   - However, it fell short of the `32/32` and `>= 95.0%` gates because on the remaining `2` abrupt / `6` gradual seeds, `P0(A)` still had active `fb_ctx >= 0` at `t=2048`, blocking `views_ready`.
   - Crucially, **mid-episode `do_flush` hurt `TinyWingV5`** across `iter10..iter12` (`flushes=5..26`): on `gradual_512_ramp`, `v5_oneshot_cusum` (`87.35%`, `0` flushes) beat `v5_cusum_settle_gate` (`84.74%` with flush; `83.06%` without flush), and flushing triggered destructive mid-fallback restarts on `pairedEven` (`94.44% -> 59.84%`).

2. **`GW2-G3` 2-XOR regression vs `a001` on fresh seeds `701..732`:**
   - Although `pure3xor_gates` jumped `+45.18 pp` (`50.07% -> 95.25%`) and `unbalanced` beat `a001` (`95.50%` vs `95.43%`) with **`t3_trig=0`** on all four 2-XOR regimes, `iter13` trailed `a001` on `joint` (`95.05%` vs `99.38%`), `pairedEven` (`82.16%` vs `100.00%`), and `newSkills` (`90.89%` vs `97.32%`).
   - Note also: `iter10` hit higher `joint=97.54%` and `pairedEven=94.44%`, confirming `pairedEven` sensitivity to the `Settle-Gate` / `escape hatch` relock timing (`shifts=111` vs `109` in `a001`). We freeze `iter13` honestly rather than cherry-picking separate builds per benchmark.

3. **`MetaWingV5` stretch shot (`32 × 37,888` ticks) — PARKED:**
   - On paired seeds `1401..1432`, `MetaWingV5` (`tail512=99.32%`, `cost=19,235`, `alarms=254`, `sh_hits=64`) slightly trailed `MetaWingV4` (`tail512=99.66%`, `cost=18,906`, `alarms=255`, `sh_hits=64`). Fresh seeds `701..732`: `tail512=99.30%`, `cost=19,235`, `alarms=254`. Replacing `MetaWingV4`'s fixed detector with 1-bit CUSUM did **not** improve `255/256` alarms or `99.66%` `tail512`.

4. **`Dual-Track BoolTensor3` single miss (`367/368`):**
   - `random_free` scored `31/32` on `off_diag_only`, `anti_collapse_T3`, and `dual_track_T3` (`1` miss out of `368`, identical across all tracks). Meanwhile `anti_collapse_T3` dropped `364/368` (`15/16` on `tempest_v2_seeds_301_316`, `30/32` on `decoy_maj3_50pct`).

5. **`SupportLut6` honest OOV limits & Residual-`M1` ceiling:**
   - `skew_42111_res_m1`: `31/32` exact supports (`99.96%`), **1** seed missed at `lutT=512` (and still `31/32`, `99.76%` at `lutT=1024`).
   - `OOV_skew_43211`: `31/32` exact supports (`99.80%`, `maj_acc=93.94%`).
   - `OOV_7var_skew211111`: **`0/32` exact supports (`88.39%` vs `maj_acc=87.95%`)** — hard architectural capacity wall because `GW_SupportLut6` is capped at `6` variables (`64` rows).
   - Initial spec note: `OOV_skew_61111` was replaced after noting that a 5-variable LTF `(6,1,1,1,1)` is mathematically equivalent to the dictator `x_0` (`6 > 1+1+1+1 = 4`).

6. **Global `-disallow-do` compiler flag omitted (frozen dependency):**
   - Frozen `Orraea-Odin/mnemosyne-bc01/src/wal_frontier.odin` (`10,239 B`, SHA-256 `afadc2eeb2ebf902e845fa2fccb0b2534f241bf97072db3225a13abce1f1423d`) uses `do`, so global `-disallow-do` cannot be passed without editing a frozen predecessor. Instead, `build-a002.ps1` enforces `do_hits == 0` statically across every file in `glasswing-tempest-a002/src/*.odin`.

7. **Standalone `a001` `V3`/`V4` text parity not re-emitted:**
   - `a001` manifests and sources stayed untouched and verified by SHA-256; `a002` re-verified `BoolTensor3` (`367/368` incl. `tempest_v2_seeds_301_316 = 16/16`) and `GW_TinyWing` (`a001` vs `v5` head-to-head), without regenerating `a001`'s `142/142` and `29/29` raw stdout dumps.

8. **One transient Odin compiler OOM spike (external environment):**
   - During the first `iter10` build attempt (overlapping with `edit_file`), Odin hit `common_memory.cpp(243) Out of Virtual Memory` (`exit -2147483645`). Retrying immediately succeeded cleanly (`4/4` tests in `228.8535ms`).
