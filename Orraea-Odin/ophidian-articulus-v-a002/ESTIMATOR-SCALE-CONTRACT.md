# ESTIMATOR SCALE CONTRACT (`REC-04`)

## Predecessor Discrepancy (`ophidian-articulus-v-a001`)

- `CUM_MEAN` stored `1×` utility (`~[-10..+99]`).
- `EMA_Q12` stored `16×` utility (`Q4`, `net_tick << 4`).
- `ucb_bonus_q4` and `fresh` were added identically to **both** estimators, making exploration bonuses **16× stronger** on `CUM_MEAN` than on `EMA_Q12`.

## Reconciled Contract (`ophidian-articulus-v-a002`)

Common fixed-point utility scale: **`S = 16` (`Q4`)**, `OP2_SCALE_SH = 4`.

- **Score:** `A_r = Q_r + B_r + F_r - C_r` (all terms strictly in `Q4` units; no double-subtracted cost).
- **Cumulative estimator (`CUM_MEAN`):** `exact_div_round_q4(j_sum, n_pulls)` using zero-division CLZ + LUT + 2 Newton steps + exact remainder correction (`max_abs_err = 0` vs Python exact rational oracle across all 10 vectors in `ESTIMATOR-PARITY-VECTORS.json`).
- **Exponential estimator (`EMA_Q4`, `β = 1/16`):** `ema_q4_update(cur_q4, net_raw)` with symmetric half-away-from-zero rounding `>> 4`.
- **Nonstationary baseline (`V8_DISC_UCB`, `γ = 15/16`):** `disc_sum_q4` and `disc_n_q8` discounted every tick via `x - (x >> 4)`.
- **Adoption threshold:** `OP2_ADOPT_THR = 4` raw utility units = **`OP2_ADOPT_THR_Q4 = 64`** in `Q4`.
