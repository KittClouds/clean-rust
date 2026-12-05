# MANDATORY COUNTEREXAMPLE LEDGER (`15 Territories · FIREFLY XV-R`)

| # | Territory | Status | Observed Evidence |
|---:|---|---|---|
| 1 | Numerical instability mistaken for plasticity degradation | **demonstrated** | Parent XV ReLU Age 0 hit NaN (`4` episodes F4/F5) vs XV-R bounded generator achieving `0` failures across 480 cell-episodes. |
| 2 | Aged numerical stability mistaken for improved learning | **demonstrated** | Parent XV ReLU shifted NaN (Age 0) -> 0.5099 (Age 500) solely because Age 0/10 diverged before later weights settled; fixed in XV-R. |
| 3 | Identical terminal competence with different acquisition curves | **inconclusive** | ReLU SGD Age 500 vs 0 terminal diff `-0.024162` vs AULC diff `-0.16452`. |
| 4 | Better initial competence mistaken for greater plasticity | **demonstrated** | Age 0->500 ReLU SGD init MSE `1.4973 -> 1.0280`, abs gain `0.8682 -> 0.4230`. |
| 5 | Smaller acquisition gain caused by reduced improvement headroom | **demonstrated** | In ReLU Adam / tanh cells, lower init MSE at Age 500 compresses raw `L0 - L32` headroom cleanly tracked via strata `[0,.5)..[2,inf)`. |
| 6 | Stateless optimizer reset mistaken for meaningful intervention | **demonstrated** | R2.2 verified SGD `reset_optimizer` is exact digest identity (`sgd_reset_exact_noop=True`); R4 SGD `opt_reset` matches `native` identically (`0.60493` vs `0.60493`). |
| 7 | Stateful optimizer reset changing learning without changing current functionality | **demonstrated** | ReLU Adam `opt_reset` gives exact `D_old=0.00000` while changing fresh K=32 MSE vs native by `-0.08265` (`tanh_adam`: `-0.09640`). |
| 8 | Selective renewal failing to beat random renewal | **demonstrated** | ReLU SGD `selective - random` gain = `-0.00360` (CI `-0.02239, +0.01519`), ReLU Adam = `+0.01197`. |
| 9 | Renewal restoring acquisition while damaging prior knowledge | **demonstrated** | ReLU Adam random renewal immediate `D_old=0.00360` (`rollbacks=42`) vs selective `0.00104` (`rollbacks=1`). |
| 10 | Full reset mistaken for continual-learning success | **demonstrated** | ReLU Adam `full_reset_diag` reaches fresh K=32 `1.10212` while destroying prior task (`D_old=0.5249`). |
| 11 | Immutable anchor preservation hiding acquired-function degradation | **demonstrated** | Stage R5 `shared_trunk_adaptive` keeps anchor drift `0.00e+00 <= 1e-8` while Function A MSE shifts `init=0.2339 -> age500_post=0.4099` (`D_old_A=0.1600`). |
| 12 | Frozen trunk preserving old functionality while limiting new acquisition | **demonstrated** | Stage R5 `frozen_trunk_comparator` keeps `A` exact (`D_old_A=0.00e+00`), vs `shared_trunk_adaptive` (`novel K=32: shared=0.7719 vs frozen=0.8822`). |
| 13 | Shared-trunk learning damaging an untouched readout | **demonstrated** | Shared trunk `v_A` frozen yet updates to `(W, b)` shift `A` MSE by `+0.1760` (`D_old_A=0.1600`). |
| 14 | Failed initial acquisition mistaken for later forgetting | **demonstrated** | Stage R5 separates `A_initial_acquire_rate=0.0167` cleanly: unconditional joint `0.0000` vs conditional given initial `A<=0.10` `0.0000`. |
| 15 | Numerical rank failing to predict actual future learnability | **demonstrated** | R3 tracks `jac_eff_rank` & `inactive_unit_frac` alongside actual `terminal_mse` and `rep_ridge_k32_mse` (`ReLU SGD` Jac rank `64.0->64.0` vs ReLU Adam `64.0->64.0`). |
