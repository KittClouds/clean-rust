# HYPOTHESIS DISPOSITION (`XVI-P1 .. XVI-P8`)

- **XVI-P1 (Exact Math References Verify):** `SUPPORTED` (`Gate_A = True`, A1 err `5.00e-07`, A6 729 seqs DP `bellman_vs_enum_max_diff = 0`).
- **XVI-P2 (Optimizer State Value Splits by Regime):** `SUPPORTED` (Related `reset-retain=+0.00462` `[+0.00136, +0.00787]`, Reversal `reset-retain=+0.09665` `[+0.01976, +0.17354]`).
- **XVI-P3 (`block8` Dormant Compression >= 25% Within 0.02 NI):** `SUPPORTED` (`75.8%` reduction, NI upper rel `+0.00000`, rev `-0.00000`).
- **XVI-P4 (Extra-Dictionary Readout & Residual vs Shared Trunk Readout):** `SUPPORTED` (`C2` `full_dict_ridge` MSE `0.000000`, `qual=1.0`, `trainable_shared_trunk` `d_old_A=0.00046`).
- **XVI-P5 (Exact Retraction vs Approximate Consolidation):** `SUPPORTED` (`max_fp64=4.88e-15`, `max_fp32=3.58e-06`).
- **XVI-P6 (Selective Renewal Positive Net Value + Reserve Opportunity):** `SPLIT_RESULT` (`D3` reserve opportunity `SUPPORTED`: `packed_with_map_compact` `3796 B` admits 6th; `D2` selective renewal net value `NOT_SUPPORTED` (`-0.00120`, `95% CI [-0.02007, +0.01768]`)).
- **XVI-P7 (Opportunity-Aware Controller Beats Strongest DEV Ordinary on E2):** `SUPPORTED` (`E2` `threshold_breakeven=0.26246` vs `controller=0.23235`, improvement `+0.03011` (`+11.47%`), `sens_stable=True`).
- **XVI-P8 (Integrity & Non-Learn Controls):** `SUPPORTED` (`C4` supplied `0.00e+00`, `E8` ambig defer `1.0000`, `C5` twins `0.5000`).
