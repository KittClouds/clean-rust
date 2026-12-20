# COUNTEREXAMPLE LEDGER (`32 Mandatory Counterexamples & Negative Territories`)

| ID | Counterexample / Territory | Observed SBP-14 Quantitative Receipt |
|---|---|---|
| `CE-01` | Stage A1 `m1_v0_t1` reset-v overshoot (`-0.595655` step) | Verified exact `-0.5956547`; `B2` related `m1_v0_t1=2013.24788` vs `m1_v1_t1=0.00895` |
| `CE-02` | Stage A1 `m1_v1_t0` double bias-correction shrinkage (`-0.015109`) | Verified exact `max_abs_err=5.00e-07`; `B2` stationary `m1_v1_t0=0.00017` |
| `CE-03` | Stage A1 `m0_v1_t1` slow warmup with stale `v` (`-0.003000`) | `B2` stationary `m0_v1_t1=0.00113` vs `m0_v0_t0=0.04216` |
| `CE-04` | Stage B2 reset vs retain under target reversal (`m1_v1_t1` vs `m0_v0_t0`) | `reversal (reset-retain) = +0.09665` (`[+0.01976, +0.17354]`, `retain=0.04439` vs `reset=0.14105`) |
| `CE-05` | Stage B2 retaining `m` without `t` vs sep clock | `sep_clock_reset_m` related `0.01013`, reversal `0.05167` |
| `CE-06` | Stage B3 discarded dormant state loses continuation gain on related | Related `discarded=0.01357` vs `block8_quant=64 B` (NI upper `+0.00000`) |
| `CE-07` | Stage B3 cold reload / replay hidden I/O & reconstruct cost | `cold_reload` I/O `528 B`; `replay_reconstruct` I/O `9216 B`, peak `9600 B` |
| `CE-08` | Stage B4 packed ridge vs iterative first-order optimizers | `packed_ridge` reversal `0.00000` vs `adam` `0.04439` vs `sgd` `0.05312` |
| `CE-09` | Stage B7 neural Age-500 continuation retains plasticity benefit? | Measured `retain=0.76139`, `reset_all=0.84299`, `reset_m=0.76018`, `reset_v=4323827325392852480.00000` |
| `CE-10` | Stage A2 Rademacher sufficiency cliff (`base` zero vs `product` 1.0) | Base MSE sum=`6.2e-33`, product=`1.0000`; expanded product=`9.9e-32` |
| `CE-11` | Stage C1/C2 readout ceiling when target exceeds base span | `C2` `base_ridge` MSE=`1.16931` (`qual=0.0000`) vs `full_dict_ridge=0.00000` |
| `CE-12` | Stage C2 non-orthogonal / random feature basis wastes budget (`2880 B`) | `random_extra_ridge` MSE=`0.75351` (`qual=0.0000`) |
| `CE-13` | Stage C2 shared trunk updates risk degrading old competence `A` | `trainable_shared_trunk` `d_old_A=0.00046`, `qual=0.0000` |
| `CE-14` | Stage C3 mixed base+residual target: fixed full dict vs online neural | `C3` `base_ridge=0.58465`, `full_dict_ridge=0.00000`, `trainable_residual_branch=0.41867` |
| `CE-15` | Stage C4 learning when public rule suffices (unnecessary training cost) | `C4` `supplied_rule` MSE=`0.00e+00` (`160 B`, `0` updates) |
| `CE-16` | Stage C5 information-theoretically blind twins (`BA = 0.5000`) | Verified exact coupled opposite hidden-target twins forced `BA=0.5000` |
| `CE-17` | Stage A7 naive scalar shrink breaks Hessian SPD (`det = -0.31`) | Verified exact `det(H_naive)=-0.31` vs `det(H_cong)=0.095` (`p*=0.625`) |
| `CE-18` | Stage D1 `diag_prior` & `map_only_prior` catastrophic forget/drift on unannounced shift | `unannounced_drift`: `gbc_full=0.14020`, `diag=0.13157`, `map_only=0.00000` |
| `CE-19` | Stage D1 naive `gbc_full` vs `corrupt p=0.25` vs lawful `selective_receipts` | `corrupt_p025`: `gbc_full=0.26698`, `selective_receipts=0.26698` |
| `CE-20` | Stage D1.1 exact retraction verified (`<=1e-8` fp64, `<=1e-5` fp32) | Measured `max_fp64=4.88e-15`, `max_fp32=3.58e-06` |
| `CE-21` | Stage D2 sham renewal / unguarded random renewal damages preserved `A` | `random_renewal` rollbacks=`45`, `mse_A=0.21509`; `sham` `mse_m=0.18262` |
| `CE-22` | Stage D2 selective renewal net value vs native (HONEST NEGATIVE/NULL BOUNDARY) | `selective_renewal` `mse_A=0.20701`, net adv `-0.00120` (`[-0.02007, +0.01768]`, `Gate_D_Renewal_Net_Value=False`) |
| `CE-23` | Stage D3 uncompacted `packed_bank` hits `3700/4096 B` cap and misses 6th context | `packed_bank`: `sixth_admitted=False` vs `packed_with_map_compact=3796 B` (`admitted=True`) |
| `CE-24` | Stage A4 break-even `H*=6` & online competitive ratio `<= 2.0` | Verified `H*=6`, max CR `1.6316` |
| `CE-25` | Stage A6 finite `T=6` (`729` seqs, `H*=6` cliff) Bellman == action enum (`diff=0`) | `cap=1` offline DP `18.0000` ties `never_compile=18.0000`, `cache_all_feasible=24.6667` |
| `CE-26` | Stage E1 stationary regime: fixed hot/static avoids controller overhead | `E1`: `static_hot=0.27856` vs `adaptive_opportunity_controller=0.17912` |
| `CE-27` | Stage E2 primary mixed bursts: `adaptive_opportunity_controller` beats all ordinary | `E2`: `threshold_breakeven=0.26246` vs `controller=0.23235` (`diff=+0.03011`, `Gate_E=True`) |
| `CE-28` | Stage E3 uniform round-robin saturates 7 hot slots (controller abstains cleanly) | `E3`: `lru=0.65525` vs `cold_compiled=0.28687` vs `controller=0.29958` |
| `CE-29` | Stage E4 rapid uniform: caching/promotion is pure overhead -> avoid hot admission | `E4`: `cold_compiled=0.28707` vs `lru=0.34511` vs `controller=0.32329` |
| `CE-30` | Stage E6 retraction + gen-switch + stale/dup rejection + valid NOOP | `E6`: `controller` cost `0.39097`, `acc=1.0000`, `noop=120` |
| `CE-31` | Stage E7 supplied rule dominates label-learning (`0` labels vs `192+` labels) | `E7`: `controller=0.09097`, `cold_compiled=0.14477` (`0` labels consumed) |
| `CE-32` | Stage E8 rank-deficient `r=8` unidentifiable queries force lawful deferral (`acc=1.0`, `ambig_defer=1.0`) | `E8`: `controller` `ident_acc=1.0000`, `ambig_defer_rate=1.0000` |
