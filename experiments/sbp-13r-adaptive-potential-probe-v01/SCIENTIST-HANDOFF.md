# INDEPENDENT SCIENTIST HANDOFF (`FIREFLY XV-R · SBP-13R`)

- **Qualification:** `HOLD` | **Pre-EVAL Source Freeze Intact:** `True` (`drift=0`)

1. **Was the original DEV/EVAL mismatch independently confirmed?** Yes (`Confirmed Defect` in `ORIGINAL-B2-DEFECT-ANALYSIS.md`: `DEV` used `standard_normal`, `EVAL` used `sample_real_inputs`, overflowing `F4` ep=6 & `F5` ep=1 under `sgd lr=0.10`).
2. **Was XV-R's new instrument numerically valid?** `True` (`gen_all_finite=True`, `fd_relu=2.83e-09`, `fd_tanh=1.73e-07`, `adam_diff=1.11e-16`, `R3 failures=0`).
3. **Did learning age impair new-task acquisition?** Under repaired bounded inputs (`500` tasks), `relu_sgd` shows `INCONCLUSIVE` (`diff=-0.02416`, 95% CI `[-0.09082, +0.04250]`, `one_sided_upper=+0.02702`).
4. **Did that conclusion depend on activation?** Comparing ReLU vs tanh: `relu_sgd=INCONCLUSIVE` (`-0.02416`), `tanh_sgd=NO_MEANINGFUL_TERMINAL_DEGRADATION` (`-0.02900`).
5. **Did it depend on optimizer?** Comparing SGD vs Adam: `relu_adam=NO_MEANINGFUL_TERMINAL_DEGRADATION` (`-0.38992`), `tanh_adam=NO_MEANINGFUL_TERMINAL_DEGRADATION` (`-0.34438`).
6. **Did initial competence change with age?** Yes (`Init MSE Age 0->500`: `relu_sgd 1.4973->1.0280`, `relu_adam 1.4973->1.0328`).
7. **Did learning speed change independently of terminal competence?** `AULC/32 (500-0)` diff: `relu_sgd -0.16452`, `relu_adam -0.41277`, `tanh_sgd -0.12798`, `tanh_adam -0.32358`.
8. **Which representation or gradient proxies tracked actual acquisition?** Parameter/feature ridge MSE (`R3.8` ReLU SGD `0.5317->0.5573`; ReLU Adam `0.5317->0.5661`) and initial-loss headroom strata.
9. **Which proxies failed?** Structural anchor alone (tautological when weights finite) and inactive-unit fraction alone when units remain active (`0.0`).
10. **Did Adam-state reset alter future learning?** Yes (`D_old=0.0`, ReLU Adam `opt_reset` vs `native`: `-0.08265`; `tanh_adam`: `-0.09640`), while SGD reset is an exact no-op (`0.0`).
11. **Did selective renewal outperform matched random renewal?** ReLU SGD `sel-rand=-0.00360` (CI `[-0.02239, +0.01519]`), ReLU Adam `+0.01197` (`Gate R-C={'relu_adam': False, 'relu_sgd': False, 'tanh_adam': False, 'tanh_sgd': False}`).
12. **Did restoration preserve the previously expressed function?** Immediate unseen old `D_old`: ReLU Adam selective `0.00104` (`rollbacks=1`) vs random `0.00360` (`rollbacks=42`).
13. **Did an actually acquired function survive shared-trunk adaptation?** In `Stage R5` (`initial A<=0.10 rate=0.0167`), shared trunk aged-500 `A` post-MSE reached `0.40986` (`A_deg=+0.17599`, `D_old_A=0.15996`).
14. **What did freezing the trunk preserve?** Exact functional identity on `A` (`D_old_A=0.00e+00`, `age500_A_post=0.23387`).
15. **What acquisition opportunities did freezing sacrifice?** Frozen trunk had `novel K=32=0.88220` vs shared `0.77190`.
16. **Did any mechanism jointly preserve acquired A and learn the novel target?** Unconditional joint continuity: Shared `0.0000` vs Frozen `0.0000` (conditional given initial `A<=0.10`: `0.0000` vs `0.0000`).
17. **Which outcomes were explained by numerical stability?** All parent `XV Stage B2/B3` Age 0 `NaN` & Age 10 `4.17e8` numbers are completely eliminated under bounded inputs and validated step sizes (`0` stability failures in `R3`).
18. **Which outcomes remain unexplained?** Behavior beyond `500` tasks, larger network widths/depths, and weight-decay or dropout interactions (excluded from bounded XV-R grid).
19. **Which original XV seams remain unresolved?** Original pre-repair `stage_e_continuity_vault.py` & `build_sbp13_deliverables.py` exact pre-edit bytes (`HISTORICAL-SOURCE-DIFF-RECEIPTS.json`).
20. **What evidence is now available for XVI?** Clean verified `float64` baseline for neural plasticity across `2x2` activation/optimizer cells (`0` nonfinite failures) plus quantified shared-trunk `A` forgetting vs frozen-trunk acquisition trade-off (`XVI-RESEARCH-QUESTIONS.md`).
