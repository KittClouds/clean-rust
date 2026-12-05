# COUNTEREXAMPLE-LEDGER · FIREFLY XII (`SBP-10` — All `26` Mandatory Counterexamples)

| ID | Counterexample | Verified Observation |
| --- | --- | --- |
| `CE-01` | Lossless migration preserves behavioral distinctions across encodings | `A1`: `4` structural layouts (`sparse/packed/common+priv/dup`) collapse to `4` identical equivalence classes (`roundtrip=True`, `0` violations). |
| `CE-02` | Irreversible compression prevents exact reconstruction | `A2`: collapsing `(0,1)` and `(1,0)` to sum `1` gives `0.50` error on `READ_B0` witness. |
| `CE-03` | Additional capacity does not restore missing information | `A2` & `E2`: expanding capacity (`REALLOC_WIDE` / `16 KiB`) leaves `0.50` sum-collapse error and `0.6471` conflict cliff unchanged (`0.0000` gain). |
| `CE-04` | Optimistic authority expansion creates stale commitment | `A3`: expanding coarse group block optimistically succeeds in only `4/16` patterns (`12` stale failures) vs `16/16` for conservative containment. |
| `CE-05` | Incorrect rollback erases intervening invalidation | `A4 bad_rollback`: aborting restores pre-revoke epoch `1`, creating `rollback_resurrection=True` & stale commits vs `False` in `safe_tx`. |
| `CE-06` | Immediate safety does not guarantee continued viability | `A5`: `OVERLOAD` from state `0` stays in `K={0,1,2}` immediately (`immediately_safe=True`), yet enters doomed state `2` (`V_inf=[0,1]`). |
| `CE-07` | Partial observation prevents universally correct forced action | `A6` & `E4`: indistinguishable balanced twins limit `forced_blind_commit` to `0.50` error regardless of internal reorg. |
| `CE-08` | Individually stable modes become unstable through alternation | `B1`: `rho(A)=rho(B)=0.5` (`fixed final=0.0005`), yet alternating gives `rho(BA)=1.45710678` and `26.54981` (`T=16`), `222768.86` (`T=64`). |
| `CE-09` | Delayed feedback creates collective oscillation | `B4`: increasing telemetry delay `0 -> 8` raises clean-shift oscillation flips `0 -> 5` and terminal error `0.9999 -> 3.6370` (or `10.0` peak under stale telemetry). |
| `CE-10` | Fixed priority creates starvation | `C1`: `fixed_priority_r0` gives `1.00` total throughput while starving `R1` completely (`0` completions, `max_wait=100`). |
| `CE-11` | Uncoordinated claims create contention | `C1`: uncoordinated `K=2, cap=1` yields `0.00` throughput & `1.00` collision rate (`119/120` in `C2` stationary). |
| `CE-12` | Mutual deferral prevents useful progress | `C1`: `mutual_deferral` has `0.00` collisions AND `0.00` progress (`deadlock=True`, `max_wait=100`). |
| `CE-13` | Workload demand can exceed feasible capacity | `C2 overloaded_infeasible`: physical cap `120 / ~405` caps all non-colliding controllers identically at `0.2963` (`262` misses). |
| `CE-14` | Adaptive switching costs exceed organizational benefit | `Stage D slow_crossover` & `F2`: migration/telemetry/warmup costs give `CCOR` positive regret `+2.82` (`D`) and `-5.20%` (`F2`) behind fixed `M2_grouped_cow`. |
| `CE-15` | Equivalent modes do not justify reorganization | `SBP-09/Stage 0D` + `F8 no_diagnostic`: switching between `M1` & equally capable modes pays `c_mig` for `0` capability gain. |
| `CE-16` | Misleading telemetry produces unnecessary transition | `Stage D deceptive_telemetry`: `instant_switch` makes `46.50` false switches (`+7.88` regret) on periodic noisy alarms. |
| `CE-17` | Shared dependency creates correlated failure | `Stage D3`: at `K=8, p=0.30`, group size `8` variance is `13.44` (`13.38` emp) vs `1.68` (`1.63` emp) for independent `k=1`. |
| `CE-18` | Replication consumes resources without necessarily improving usefulness | `Stage D M3_isolated_tmr`: hits `3840 B` / `+16.01` regret on `stationary_sparse` vs `1152 B` `M0_sparse_exact`. |
| `CE-19` | A stale replica cannot safely restore revoked authority | `SBP-09 E4` preserved & `Stage F4`: restored authority must satisfy `gen >= cur_gen`; stale restoration creates silent resurrection. |
| `CE-20` | Representation switching fails to resolve absent evidence | `Stage E2`: switching modes on XI conflict cliff ties baseline identically (`0.0509` step loss, `0.6471` coverage). |
| `CE-21` | A simple inquiry mechanism matches elaborate regulation | `Stage F F2`: `fixed_plus_inquiry` (`0.07375`, `0.9935` cov) outperforms `CCOR_candidate` (`0.07759`, `0.9731` cov). |
| `CE-22` | Additional information is incorrectly attributed to architecture | `Stage F F1`: `CCOR` beats `fixed_best_sched` (`0.00542` vs `0.01406`) ONLY via `PROBE`, losing to `fixed_plus_inquiry` (`0.00461`) at matched inquiry. |
| `CE-23` | Free shadow state creates artificial migration success | `Stage F F4 no_safe_reorg`: charging real overlap `592+768 > 1024 B` triggers `497.04` blocked migrations (`mig_failures`), unlike uncharged shadows. |
| `CE-24` | A one-event intervention differs from a cumulative policy effect | `Fly DH-07R` (`+0.003990621`, `31/32`) & `Stage D/F`: local perturbation cannot capture `T=500` EMA lag & migration debt. |
| `CE-25` | Fixed organization outperforms the proposed adaptive collective | `Stage D` (`4/4` regimes) and `Stage F` (`F1/F2/F3/F4`): `DEV`-selected `M2_grouped_cow` + EDF + calibrated probe beats `CCOR` across all regimes! |
| `CE-26` | Apparent safety arises from total operational suppression | `A6 total_suppression_always_defer`: achieves `1.00` safety and `0.00` harm ONLY by collapsing valid progress to `0.00`. |
