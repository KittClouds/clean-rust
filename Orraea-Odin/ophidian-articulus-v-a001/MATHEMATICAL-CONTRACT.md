# Mathematical Contract (`ophidian-articulus-v-a001`)

All arithmetic in `src/*.odin` is pure integer / `Q12` fixed-point (`Q12_ONE = 4096`), **zero floats, zero `do`, zero `/` or `%` operators**.

## 1. Admitted Relationship Space (`REL_A`, `REL_B`, `REL_COOP`)

At each tick `t`, the organism chooses **exactly one** relationship `r ∈ {0: REL_A, 1: REL_B, 2: REL_COOP}`:
- `REL_A` (`WALSH` alone): observes `x_idx ∈ 0..15` only (never `y_idx`). Maintains integer online predictor `cnt_A[x_idx]` (accumulated signed label evidence, clamped `[-127, 127]`).
- `REL_B` (`CAP` alone): observes `y_idx ∈ 0..15` only (never `x_idx`). Maintains integer online predictor `cnt_B[y_idx]`.
- `REL_COOP` (`WALSH ⋈ CAP` over wire `A -> B`): `WALSH` sends `x_idx` across the `TileWires` link to `CAP`, which indexes the joint table `cnt_AB[(x_idx & 3) << 2 | (y_idx & 3)]` (or exact parity/joint 4-bit state `(x_bit << 1) | y_bit` plus 4-bit `(x_idx & 3, y_idx & 3)`!). Charges explicit communication cost `M = 1` packet and extra work cost `W = 1`.
- **No privileged feedback:** Only the executed relationship `r` updates its predictor `cnt_r`, its utility estimate `J_hat[r]`, and its pull count `n[r]`. Unexecuted relationships only increment `age[j] += 1`.

## 2. Two Matched Estimators (`Q12` Fixed-Point)

1. **`CUM_MEAN` (`est = 0`):** exact integer cumulative mean via pre-shifted running sum + integer reciprocal (`n[r]` maintained with CLZ-indexed LUT? Or exact shift/compare — wait: to keep `src/*.odin` strictly zero-`/`, we use a zero-div fixed-point **harmonic/reciprocal LUT + 2 Newton steps** `q12_div_by_u32(sum, n)` with `0` hardware divisions!).
2. **`EMA_Q12` (`est = 1`):** exact exponential moving average: `J_hat[r] += (net_r - J_hat[r]) >> 4` (alpha = `1/16`, pure bit shift!).

## 3. Epistemic State & Viscosity Update Laws

For each relationship `i ∈ {0, 1, 2}`:
`E_i = (J_hat_i, n_i, age_i, nu_i, tau_i, last_probe_t, prev_J_i)`

When an investigation (probe of non-incumbent `i ≠ best`) finishes a `probe_len = 8`-tick real execution window:
- Measured probe gain: `G_i = J_probe - J_incumbent_ref` (net of real work/comm/probe costs).
- **Primary `V6_ASYM` / `V6_ADD` / `V6_MUL` / `V6_DUAL` / `V6_CTX` / `V6_OUTCOME_TAU` / `V6_LST`** update `nu_i ∈ [NU_MIN, NU_MAX]` (`[0, 1024]`) and derive next reconsideration interval `tau_i = Phi(nu_i, u_i, J_hat_i)`!
  - Productive investigation (`G_i > 0`): **soften** `nu_i` (re-check sooner).
  - Unproductive investigation (`G_i <= 0`): **thicken** `nu_i` (wait longer, up to cap).
  - **Wait-free silent-opportunity floor:** `tau_i` is finite and bounded, so an organism never goes permanently blind even under high `nu_i`, yet avoids wasting probes on repeatedly useless relationships!
- **`V7` (Relational Credit):** extends `V6` with signed `crd_clamp` surplus attribution (`rel_credit[i]`), boosting reconsideration speed when a rival organ recently showed positive surprise or reducing `nu_i` asymmetrically for cooperative synergy vs redundant solo arms.

## 4. Economics (Raw Metrics Reported Separately!)

$$J_{\text{life}} = \sum_{t=1}^{T} r_t - \lambda_W W - \lambda_M M - \lambda_I I$$

Default integer cost units:
- `r_t = +100` if prediction equals true `Z_t`, else `0` (raw accuracy reported separately!).
- `W` (`work`): `REL_A = 1`, `REL_B = 1`, `REL_COOP = 2`.
- `M` (`comm`): `REL_A = 0`, `REL_B = 0`, `REL_COOP = 1` (real `Axon_Packet_64` over `A -> B`).
- `I` (`investigation`): `1` extra charge on each deliberate probe tick.
- Sensitivity reported across three `(lambda_W, lambda_M, lambda_I)` regimes: `(1, 2, 2)`, `(2, 8, 4)`, and `(0, 0, 0)` (pure accuracy).
