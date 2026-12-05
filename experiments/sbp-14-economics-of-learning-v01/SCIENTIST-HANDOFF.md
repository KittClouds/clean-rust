# SCIENTIST HANDOFF (`33 Required Questions · SBP-14`)

## I. Exact Mathematical Answers (`Stage A1–A7`)
- **Q1 (`m` vs `v` vs `t` mechanisms):** `m` biases step direction (`m1_v1_t1` reversal `-0.024` vs `m0_v0_t0` `+0.030`); `v` scales curvature (`m1_v0_t1` reset-v causes `-0.5956547` overshoot); `t` controls bias correction (`m1_v1_t0` `-0.015109` vs `-0.030000`).
- **Q2 (`t` vs `m`/`v`):** Resetting `m` requires resetting `tm` (`sep_clock_reset_m`) so bias correction isn't suppressed to `0.1x` (`-0.003` vs `-0.030`).
- **Q3 (Exact break-even `p*` & `H*`):** One-reuse `p* = 0.625`; rent-vs-learn `H* = 6`, max CR `1.6316`.
- **Q4 (Finite offline DP vs zero-foresight online):** `T=6`, `cap=1` (`729` seqs) Bellman DP == brute-force enum (`max_diff=0`) gives mean `18.0000`, tying `never_compile=18.0000` cleanly at `H*=6` while beating `cache_all_feasible=24.6667`.
- **Q5 (Naive shrink SPD failure vs congruence):** `det(H_naive) = -0.31 < 0`, repaired via congruence `det(H_cong) = 0.095 > 0`.
- **Q6 (Preservation minimum norm cliff):** Exact `min||dw|| = |delta|/r` (`1.0` at `r=1`, `33.333333` at `r=0.03`, infeasible at `r=0`).

## II. Empirical Comparative Results (`Stages B, C, D, E`)
- **Q7 (Stage B optimizer value):** Related `(reset-retain)=+0.00462` (`[+0.00136, +0.00787]`); Reversal `=+0.09665` (`[+0.01976, +0.17354]`).
- **Q8 (`block8` dormant compression):** `64 B` vs `264 B` (`75.8%` reduction), NI upper rel `+0.00000`, rev `-0.00000`, `Pass=True`.
- **Q9 (Cold reload / replay economics):** Dormant `64 B` avoids `528 B` reload I/O and `9600 B` peak replay overhead.
- **Q10 (Whole-lifecycle `packed_ridge` vs optimizers):** Reversal `packed_ridge = 0.00000` vs `adam = 0.04439` vs `sgd = 0.05312`.
- **Q11 (Neural Age-500 continuation B7):** `retain_all=0.76139`, `reset_all=0.84299`, `reset_m=0.76018`, `reset_v=4323827325392852480.00000`.
- **Q12 (Initial `A` competence):** Min family `A <= 0.10` rate = `1.0000 >= 0.90`.
- **Q13 (`C1`–`C3` readout vs expansion):** `C2` `base_ridge=1.16931`, `full_dict_ridge=0.000000`, `trainable_residual_branch=0.77420`; `C3` `full_dict_ridge=0.000000`, `trainable_residual_branch=0.41867`.
- **Q14 (`C2` random dictionary penalty):** `random_extra_ridge` uses `2880 B` and reaches only `0.75351` MSE (`qual=0.0000`).
- **Q15 (Residual vs shared trunk interference):** `C2` `trainable_shared_trunk` `d_old_A=0.00046` vs `trainable_residual_branch` `0.00000` (`0.0`).
- **Q16 (Stage D1 `diag` / `map_only` vs `gbc_full`):** `unannounced_drift`: `gbc_full=0.14020`, `diag=0.13157`, `map_only=0.00000`.
- **Q17 (Stage D1.1 exact retraction):** `max_fp64=4.88e-15 <= 1e-8`, `max_fp32=3.58e-06 <= 1e-5` (`Gate_D_Exact_Retraction=True`).
- **Q18 (Stage D2 renewal net value):** Honest negative/null result (`Gate_D_Renewal_Net_Value=False`): `selective_renewal` net adv vs `native` = `-0.00120` (`[-0.02007, +0.01768]`), `mse_A=0.20701`, `rollbacks=0` vs `random=45`.
- **Q19 (Stage D3 adaptive reserve):** `packed_bank` hits `3700 B` and misses 6th (`admitted=False`); `packed_with_map_compact` compacts cold context to admit 6th at `3796 B`.
- **Q20 (Stage E2 primary mixed burst):** `controller=0.23235` vs prospective `threshold_breakeven=0.26246` (`diff=+0.03011`, `+11.47%`, `Gate_E=True`).
- **Q21 (Stage E1/E3/E4 workload regimes):** `E1` `static_hot=0.27856`; `E3` `cold_compiled=0.28687`; `E4` `cold_compiled=0.28707` vs `lru=0.34511` vs `controller=0.32329`.
- **Q22 (Stage E5/E6 recurring & lawful revision):** `E5` `controller=0.23066`; `E6` `controller=0.39097`, `noop_receipts=120`, `ident_acc=1.0000`.
- **Q23 (Hot arena tiers `256/512/1024 B` & `.5x/2x` sensitivity):** `controller` beats `threshold_breakeven` across all 6 sensitivity axes (`sens_stable=True`) and hot tiers `{'hot_1024B': {'adaptive_opportunity_controller': 0.232349, 'lru': 0.293462, 'threshold_breakeven': 0.26235}, 'hot_256B': {'adaptive_opportunity_controller': 0.232297, 'lru': 0.276401, 'threshold_breakeven': 0.264174}, 'hot_512B': {'adaptive_opportunity_controller': 0.232349, 'lru': 0.289162, 'threshold_breakeven': 0.262459}}`.

## III. Structural Negative Boundaries (`C4, C5, E7, E8`)
- **Q24–Q27 (No-learning-necessity & information boundaries):** `C4 supplied_rule` `0.00e+00` (`0` updates); `E7` `0` labels (`cost=0.09097`); `C5` twins `0.5000`; `E8` `ambig_defer_rate=1.0000`, `ident_acc=1.0000`.

## IV. Engineering Governance, Freeze, Cost & Next Steps (`Q28–Q33`)
- **Q28 (ABI & zero-leak compliance):** `all_forbidden_blocked=True`, `exposure_events=21`, DEV selection cleanly preceded frozen EVAL.
- **Q29 (Lifetime physical ledger vs logical accounting):** `Min host avail = 6247.4 MiB >= 2048 MiB`; physical hot/cold allocation ledger violations = `0`.
- **Q30 (Replay & hash reproduction):** `freeze_integrity=True`, `pycache_count=0`, raw per-episode gzip trajectories saved across `B, C, D, E`.
- **Q31 (Qualification posture):** Strictly `Qualification: HOLD` / `Independent exploratory research` / `ai_only` review; zero canonical promotion or external claim.
- **Q32–Q33 (Open risks & XVII handoff):** See `OPEN-QUESTIONS.md` and `XVII-RESEARCH-QUESTIONS.md` (`XVII` not executed).
