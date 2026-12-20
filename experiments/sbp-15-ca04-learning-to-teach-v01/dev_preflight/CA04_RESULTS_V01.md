# FIREFLY XVII · CA-4 Empirical Results (`sbp-15-ca04-learning-to-teach-v01`)

- **Qualification:** `HOLD` | **Review:** `ai_only` | **Manifest SHA-256:** `DEV_DRY_RUN`
- **Integrity Gates `G0..G10`:** `11/11 PASS` (`G11` registration next)

## Phase Summary
1. **Phase P0 (`G0`):** `15/15` (`d=3`) & `15/15` (`d=4`) genuine end-to-end `A0->B1->A2->B3`; cross-process IPC verified; drift detection & reacquisition `100%`.
2. **Phase P1 (`G1`):** All analytical fixtures match to `<= 1e-12`; `262,144`-pt quadrature Bayes table matches workbench reference; diagonal boundary verified.
3. **Phase P2 (`G2, G3, G4`):** `1,200` recipients (`100` x `4` kappas x `3` seeds) x `4` sigmas x `32` targets. `T3 == T4` exact equivalence documented (`0.00e+00`). At `kappa=30, sigma=0.1`: `T4` vs `T0` `59.34%` reduction; `T5` vs `T2` `46.25%`.
4. **Phase P3 (`G5`):** Equation-equivalent recipient eigenframe prep `Q_hat` reduces sequential error by `96.86%` vs canonical; diagonal canonical blindness & mixed-domain deferral `100%` verified.
5. **Phase P4:** Query-equivalent `S=(e,d)` diverges post-update (`1.2587`); `D2` history beats `D1` `22.14%`; `D3` surprise revalidation cuts post-shift error `48.30%`; rapid-drift negative-economics documented.
6. **Phase P5 (`G6`):** Serialized artifact executes identically with source teacher destroyed & in `--ipc-worker` (`2/2`); stale/corrupted/incompatible controls rejected `100%`.
7. **Phase P6 (`G7`):** Mutual teaching `A->B` (`44.47%`) & `B->A` (`41.43%`); causal `P6-B` `R2` beats `R1/R3/R7`, matched by independent `R5/R6`.
8. **Phase P7 (`G8, G9`):** Witness `(1,1)` vs `(0,1)` exact; `100%` pass across all `6` continuity sub-cases; full 12-component budgets & break-even `N*` curves reported honestly.

## Hypotheses
- **`CA4-H1` (`Supported`):** Exact 2D fixture: P_A (e1,e2)=1.0625 vs (e2,e1)=0.125; Batch zero-error tie verified (0.00e+00); continuous 4D kappa>=3 order spread verified.
- **`CA4-H2` (`Supported within restricted scope`):** Public calibration recovers G_hat up to column normalization within action-space domain (canonical-only cannot separate diagonal matrices; P1.4 & P3 diag diff = 0.0). At k=30, sigma=0.1, T4/T3 reduces MSE vs fixed by 59.34% (CI95 [1.1798149573216077, 2.4144010179455035]); T3 ordinary sys-id is computationally identical (max diff 0.00e+00).
- **`CA4-H3` (`Supported within restricted scope`):** Strong gains across independent N(0,I) future targets on ill-conditioned anisotropic recipients (k=30, sigma=0.1: T4 vs T0 59.34%, T5 vs T2 cold label-aware 46.25%), tapering cleanly to zero advantage on isotropic kappa=1 (0.0000 vs 0.0000).
- **`CA4-H4` (`Supported within restricted scope`):** Exact equation equivalence verified (diff 2.02e-15); recipient-specific Q_hat frame prep reduces sequential MSE vs canonical by 96.86% (mean reduction +1.3961); zero gain over batch solver (batch err 5.52e-31); unsupported mixed domain triggers explicit deferral.
- **`CA4-H5` (`Supported`):** Query-identical S=(e,d) states diverge post-update (pre diff 0.00e+00, post 1.2587); history-conditioned D2 beats static D1 by 22.14%; public surprise revalidation D3 detects abrupt drift 94.4% within <=2 tasks and cuts post-shift MSE by 48.30%.
- **`CA4-H6` (`Supported within restricted scope`):** P6-A mutual teaching supported (A->B 44.47%, B->A 41.43%). P6-B causal mediation shows R2 outperforms R1 ordinary (-0.0711) and ablated R7, mediated by freed calibration budget from Task-1 mastery; however, independent batch R5 (+0.1329) and direct transfer R6 match R2, falsifying provenance exclusivity.
- **`CA4-H7` (`Supported within restricted scope`):** Serialized TeachingArtifact executes identically after source-teacher removal & in cross-process IPC (2/2), cutting MSE vs cold by 57.09% on calibrated recipient reuse; fails blindly on unfamiliar recipients unless recalibrated (advantage over unfamiliar blind +1.5835); rejects stale/corrupted/incompatible artifacts 100%.
- **`CA4-H8` (`Supported within restricted scope`):** Full 12-component costs charged: Regime A (k30, s=0.01) breaks even at N*=16; Regime B at N*=32; Regime D (isotropic/noisy) and P4 rapid-scramble never break even within N<=128.
