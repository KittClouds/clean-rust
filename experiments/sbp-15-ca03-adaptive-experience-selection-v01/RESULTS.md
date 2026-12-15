# FIREFLY XVII · CA-3 Results: Adaptive Experience Selection, Experience Bases & Reciprocal Learning

- **Campaign:** `sbp-15-ca03-adaptive-experience-selection-v01` (`Qualification: HOLD`, `Review: ai_only`, `Frozen Experimental Design v1.0`)
- **Prerequisite Gate P (`sbp-15-ca02-audit-admission-v01-a002`):** `PASS` (`17/17` checks, verified via live Library readback)
- **All 9 CA-3 Gates (`Gate_P`, `CA3-A..H`):** `PASS`
- **EVAL Wall / Memory:** `333.60s`, process-tree peak `74.586 MiB`, priority `0x4000`, freeze drift `0`, pycache `0`

## Summary of Stage Results & Hypotheses (`CA3-H1..H8`)
- **`CA3-H1_transported_rank_selection` (`supported`):** A1 exact GL(3,2) rank=3.0 vs blind 3.701176 (-18.94%); A4 120/120 independent rescue vs 0/120 redundant; ordinary static/pooled rank solver ties at 3.0 when geometry known.
- **`CA3-H2_selector_acquisition_in_hidden_worlds` (`supported_with_control_caveat`):** Phase B d=8 p=1 cached=81.34 vs blind=94.17 queries (-13.4%); ordinary zero-cache public-x (40.0) and known-linear controls tie cached d=4.
- **`CA3-H3_cross_task_cost_reduction` (`supported_when_stable_scoped`):** Gain holds iff mapping retention p > 0 exceeds validation/update cost; at p=0.0 drift eliminates reuse gain and adaptive drift-repair reverts safely to blind expectation.
- **`CA3-H4_goal_directed_info_value` (`supported_when_anisotropic_scoped`):** C1 exact 617x risk-gain contrast (50.0 vs 0.081); heterogeneous goal MSE 0.47576 vs D-opt 0.56061, while deterministic preplanned same-info ties exact-for-exact under known Gaussian covariance.
- **`CA3-H5_nonmyopic_allocation_and_reset` (`scoped_no_forced_superiority`):** A3 scout+probe 1.0 vs myopic 0.50; D1 exact [1,0,1]=1.88237 vs known-mode 1.52031; in continuous DEV-calibrated chains D5 b=4 k=30 loss=0.00134 vs D1 0.00163, D6 b=12 k=100 loss=0.00001 (resets=0.00).
- **`CA3-H6_reciprocal_enablement_and_inverse_necessity` (`supported`):** Stage E d=4 full reciprocal B3 recovery=100.0% (all-hyperplane escape=100.0%) vs no-inverse rank-only=53.6%, sham GL=51.9%, stale pi0=53.6%; centralized same-info (100.0%) & raw-forwarding tie on equal info.
- **`CA3-H7_drift_and_invalidation` (`supported`):** Stale pi0 escape=53.6%, Phase B p=0.5 drift recovery maintains 100% competence via rank check & adaptive basis update, Stage F invalidation forks 20/20.
- **`CA3-H8_multi_dimensional_economics` (`supported_scoped_to_amortization`):** Break-even requires (H-1)*p*(E_blind-d) > calibration + basis wire + validation cost; Stage P-a002 F5 conservative certificate negative economics preserved honestly (33.3% vs F6-U 66.7%).

## Key Artifacts
- `EXACT-GEOMETRIC-REFERENCES.md` & `EXACT-COMBINATORIAL-WITNESSES.json`
- `EXPERIENCE-BASIS-ATLAS.md` & `EXPERIENCE-BASIS-RESULTS.json`
- `FUNCTIONAL-INFORMATION-ATLAS.md` & `FUNCTIONAL-INFO-RESULTS.json`
- `NONMYOPIC-ALLOCATION-ATLAS.md` & `NONMYOPIC-RESULTS.json`
- `RECIPROCAL-EXPERIENCE-SELECTION-ATLAS.md` & `RECIPROCAL-EXPERIENCE-RESULTS.json`
- `EXPERIENCE-ECONOMICS-ATLAS.md` & `EXPERIENCE-ECONOMICS-AND-PARETO-FRONTIER.json`
- `COUNTEREXAMPLE-AUDIT-REPORT.md`, `SCIENTIST-HANDOFF-35-QA.md`, `CA3-GATES-AND-HYPOTHESES.json`
- `ENVIRONMENT-AND-MONITOR-RECEIPTS.json`, `COMPLETE-EXECUTION-LIFECYCLE.json`, `FROZEN-EXPERIMENTAL-DESIGN.json`
