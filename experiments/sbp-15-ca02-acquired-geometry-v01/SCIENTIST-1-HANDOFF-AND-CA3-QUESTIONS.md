# Scientist 1 Handoff Ledger & CA-3 Exploratory Questions

## 38 Grounded CA-2 Q&As (Observed Only from Frozen Run)

1. **Q1 Central Question Answer:** Yes within verified calibrated domains: a collective can compute certified stagewise spectral error radii (`eps_M_i`) using only public support/audit statistics (`pooled valid=20.00%`, `issued=20.0%`, `cond_viol=0` across `600` Gaussian chains) and refuse unsafe downstream bridges when `eps > 0.10`.
2. **Q2 Stage 0 Worker Boundary:** Verified inside isolated OS child process (`pid=26324`, `os_peak_wss=35.40 MiB`) with `17/17` real state-mutation rejections and clean AST scan.
3. **Q3 Noiseless Scaling & Identifiability (`A1`–`A6`):** `B_hat - B = (E - B D) H^-1` (`0` residual bias in `A1, A3, A4, A6`) shows composite output consistency cannot detect orthogonal misalignment (`A3: relF=sqrt(2)`), scalar bias (`A4: 2/1.1`), or null-space components (`A6`).
4. **Q4 Rank-One E-Optimality (`A9`):** Verified exact `lambda_min(G + v v^T) = min(lambda_1 + 1, lambda_2)` for `d in {2,4,8}` (`abs_err <= 1e-10`).
5. **Q5 Clean `sigma=0` Exactness:** All primary noiseless `kappa in {1,10,30,100}` achieved `max relF <= 1e-7` under `R2` (`clean_b_ok=True`).
6. **Q6 Reciprocal (`R2`) vs Isolated (`R0`):** Under `kappa=10, sigma=0.001`, `R2` achieves mean bounded loss `0.00175` (`83.6%` comp) vs `R0` `1.0000`.
7. **Q7 One-Way (`R1`) vs Reciprocal (`R2`):** `R1` stops after `A->B`, losing `A->B->A->B` stages `2,3` (`R1 loss=0.6667`).
8. **Q8 Product-Only (`R3`):** Fits composite `P_hat_i` well (`R3 joint loss=0.00000`) but defers 100% of standalone novel modules.
9. **Q9 Centralized vs Distributed Sequential (`R4` vs `R2`):** Max numeric diff `<= 0.00e+00` when sequential, while `R4` requires raw support forwarding.
10. **Q10 Regularization (`R5` Ridge, `R6` TSVD):** DEV-calibrated Ridge (`alpha_mult=0.0001`) & TSVD (`cutoff=1e-12`) preserve stability (`R5 k=100, s=.001 med=0.39195` vs `R2 0.70046`).
11. **Q11 Spectrum-Matched Sham (`R7`):** Preserving spectrum alone fails downstream competence (`k=10, s=.001` comp=`0.0%`).
12. **Q12 Local vs Inherited (`R2` vs `R8`):** Excess error grows sharply with `kappa`: at `k=100, s=.001`, `R2` mean loss `0.51485` vs `R8` oracle `0.51781`.
13. **Q13 Joint EIV (`R9`):** Trust-Region LM (`max_nfev=80`) reduces loss in `k=30, s=.001` (`R9 loss=0.17448` vs `R2 0.17448`).
14. **Q14 Norm Projection (`R10`):** Projecting to `||M||_F = sqrt(d)` trades residual fit (`k=30, s=.001`: `R10=0.14750`).
15. **Q15 Sample Size Stress (`n in {4, 16}`):** Minimal sample `n=d=4` amplifies `R2` error (`k=30` loss `0.21339`) vs `n=16` (`0.13587`).
16. **Q16 Support Conditioning (`kx=10`):** Anisotropic input support raises `k=30` `R2` loss to `0.33179`.
17. **Q17 Dimension `d=8` Stress:** Scales cleanly under `R2` (`d=8, k=30, kx=1` comp=`33.3%`).
18. **Q18 Singular Rank `d-1` Stress:** Correctly rejected as rank-deficient (`R2` deferred full maps, `T-SVD` partial rank only).
19. **Q19 Deterministic Spectral Bound (`C3`):** Zero violations across all bounded perturbation tests (`violations=0`).
20. **Q20 Simultaneous Gaussian Coverage (`C1-C2`):** `600` chains -> `120/600` valid (`Wilson95=[16.99%, 23.39%]`), `cond_viol=0`.
21. **Q21 Conditional `U0` vs Propagated `U1` (`C4`):** `k=30, s=0.001` empirical 95% joint coverage `U0=32.5%` vs `U1=88.3%`.
22. **Q22 Shared Ancestry (`C5`):** Shared ancestor draw induces pairwise correlation `-0.380` across descendants.
23. **Q23 Misspecification Under Bias/Shared Source (`C7`):** Rank-1 bias (`valid=0.0%`) and shared source (`0.0%`) invalidate nominal Gaussian certs as expected.
24. **Q24 Certificate Payload Size (`C8`):** Scalar spectral radius takes `29 B` vs diagonal `89 B` vs full `d^4` tensor `1209 B`.
25. **Q25 1-Audit Primary Contrast (`D`):** Weak-direction `D3` beats random `D2` sharply at `k=30` (`med 0.00465` vs `0.00672`) and `k=100` (`0.00949` vs `0.01457`).
26. **Q26 Bank Constrained Selectors (`D5-D8`):** Bank E-opt (`D6` `k=100,b=1` med `0.00990`) closely tracks unconstrained weak (`0.00949`) and D-opt (`0.00991`).
27. **Q27 Strongest-Direction Audit Failure (`D4`):** Auditing strong eigenvector gives negligible improvement over `D0` (`k=100,b=1`: `D4 0.04913` vs `D0 0.04914`).
28. **Q28 Paid Direct-Only Baseline (`D_direct_only_d`):** Achieves uniform `k`-invariant accuracy using `d` pure direct vectors, at the explicit price of `d` audits + losing zero-audit low-`k` economy.
29. **Q29 Heteroscedastic Audit Noise (`D9`):** Weighted E-opt mitigates variance spike along `u_weak` (`med 0.00765` vs unweighted `0.00850`).
30. **Q30 Execution != Teaching (`E1`):** `1610` noisy links show competent donor execution yet failed recipient competence.
31. **Q31 Matched Orientation Perturbation (`E2`):** `k=100` weak-axis `0.001` error causes `med relF=0.03911` vs strong-axis `0.03464`.
32. **Q32 Stateful Causal Forks (`E3`):** Across all `720` transitions in `LearnerWorker`, `remove_bridge`, `withheld_support`, and `donor_off` achieve `100%` clean refusal + `100%` prior retention (`<=1e-12`).
33. **Q33 Bi-Directional Teaching (`E5`):** `A->B` (`46.6%`) and `B->A` (`39.1%`) behave symmetrically across reciprocal schedules.
34. **Q34 Public Indicator Discrimination (`E6`):** `smin(H_prev X)` achieves AUC `0.9408` predicting downstream competence.
35. **Q35 DEV `F4` Condition Threshold:** Selected `10.0` purely on DEV.
36. **Q36 Governed Policy `F5` vs Fixed `F2`:** In `k=30, s=.001`, `F5` achieves `33.3%` comp using `3.35` audits/chain vs `F2`'s `6.00`; in `k=100, s=.01`, `F5` defers unsafe bridges (`3.00` defers/chain).
37. **Q37 Holm Multiplicity Control:** `26` predeclared contrasts adjusted via Holm-Bonferroni (`CA02-GATES-AND-HYPOTHESES.json`).
38. **Q38 Resource & Freeze Audit:** Priority verified `0x4000`, tree OS peak `77.99 MiB` (`< 2048 MiB`), freeze drift `0`, `__pycache__` `0`, runtime `95.50s`.

## Open Scientific Questions for CA-3

1. Can an adaptive CA-3 teaching curriculum allocate multi-stage audit budgets dynamically *across* donors (`i -> j`) rather than greedy stage-local E-optimality?
2. How should `CA-3` propagate tightened elliptic/matrix-variate covariance sets (`U1`-derived instead of isotropic spectral balls) so certificates stay tight without becoming too small to cover shared ancestry?
3. When should a collective split/branch vs request direct anchor repair vs re-fit via joint EIV (`R9`) under non-stationary `sigma`?
