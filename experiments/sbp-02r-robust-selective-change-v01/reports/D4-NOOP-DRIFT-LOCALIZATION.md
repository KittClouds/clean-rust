# D4 No-Op Drift Localization (`A1`)

## Summary Conclusion
SBP-02 reported `G08_noisy_sparse_storage` in `D4_noop_50steps` as `final_target_err = 0.0000`, `noop_err = 0.0000`, and `protected_drift = 0.4755` (`art_03d22fad14ec39c7`).
Replaying [exp01_worlds_cd.py](file:///C:/code%20land/clean-rust/experiments/sbp-02-atlas-selective-change-v01/src/exp01_worlds_cd.py) lines 266–336 reveals **an experimental harness state-leakage bug (`V_cur` shared and mutated across mechanisms)**, combined with correlated `0/1` slot misrouting:

1. **Exact Harness Bug (`lines 267, 269, 285, 291`):**
   - `V_cur` was initialized once per episode (`V_init = V_cur.copy()`), then shared across all 6 mechanisms in `for mk in mechs:`.
   - For dense mechanisms `G01..G06`, `v_req = (M @ K_clean[:, tgt]).copy()` AND line 291 executed **`V_cur[:, tgt] = v_req`**! Because dense `M` suffered cumulative interference during preceding steps, `V_cur` was mutated away from `V_init`.
   - When `G08_noisy_sparse_storage` ran last in `mechs`, `sp_v` was initialized from the *already mutated* `V_cur` (`line 272`), and line 285 passed `v_req = V_cur[:, tgt]` into `sp_v[b] = v_req.copy()`.
   - Therefore `sp_v[b] - old_v = 0` (`noop_err = 0.0`) and `aft[:, 0] - V_cur[:, 0] = 0` (`final_target_err = 0.0`), while line 335 scored `aft[:, 2:12] - V_init[:, 2:12]` and measured the **pre-existing dense mutation** (`0.47546`)!
2. **Exact Step-by-Step Replay Numbers:**
   - Reproduced SBP-02 mean protected drift: `0.47546` (`slot_drift_2_11_vs_vinit_mean = 0.47546`).
   - G08 slot routing misroutes during 1,500 noisy writes (only between correlated keys `0/1`): `0 / 1500`; fixed-probe readout misroutes: `0`.
3. **Clean Isolated `G08` Replay (Zero Cross-Mechanism State Leak):**
   - `unchanged_value_replacement_sp_v`: `final_target_err = 0.0`, `protected_drift (keys 2..11) = 0.0`, `write_misroutes (0<->1) = 0`.
   - `explicit_zero_increment_noop`: `final_target_err = 0.0`, `protected_drift (keys 2..11) = 0.0`, `noop_err = 0.0`.

**Stage A Ruling:** SBP-02 `D4_noop_50steps` cross-mechanism results are **BLOCKED** from causal claims until re-run on isolated clean per-mechanism state `V_init.copy()`. Note also `D4` ran `50` steps (not `100`).
