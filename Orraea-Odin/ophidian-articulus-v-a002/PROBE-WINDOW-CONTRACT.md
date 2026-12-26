# PROBE WINDOW CONTRACT (`REC-05`)

- **Shared executor:** `select_rel_tick` + `start_probe` + `post_tick_update` in `src/op2_policy.odin` governs probe initiation, duration, evidence collection, interruption, and adoption across **all compatible arms (`V1..V8`)**.
- **Matched window axis:** `L ∈ {1, 8, 32}` evaluated across `V1..V8` (redundant `V0_FIXED` cells pruned transparently for `L > 1`).
- **Incumbent reference tracking:** At probe start, `probe_inc_ref_q4 = rels[incumb].j_hat_q4` and `probe_inc_age = rels[incumb].age` are captured and logged (`inc_age_sum`, `inc_age_cnt`).
- **Common adoption rule:** `gain_q4 = exact_div_round_q4(probe_acc_raw, probe_len_cur) - probe_inc_ref_q4 > 64` (4 raw utility units).
- **Interruption rule:** If `probe_budget > 0` expires mid-probe, the probe terminates immediately and increments `n_probe_int`. Started (`np_start`), completed (`np_done`), and interrupted (`np_int`) counts are reported separately.
- **Canonical comparison:** Legacy A001 1-tick UCB semantics are preserved exclusively under `R0_HIST` (`legacy_a001_ucb_1t = true`).
