# FIREFLY XVII · CA-2 (`sbp-15-ca02-acquired-geometry-v01`) — Final Results

- **Campaign:** `sbp-15-ca02-acquired-geometry-v01` | **Review:** `ai_only` | **Qualification:** `HOLD`
- **Parent (Immutable):** `research:run:sbp-15-ca01-anchored-acquisition-v02:firefly17-ca01r-20261203t1320z:a001`
- **Cumulative Execution:** `95.50 s` wall / `86.31 s` CPU | Process-Tree Peak `77.99 MiB` (`priority=0x4000`)

## Gate Scorecard (`CA2-A..CA2-H`)

| Gate | Status | Key Observation |
|---|---|---|
| `CA2-A_instrument_and_isolation` | `PASS` | `{"negative_ok": true, "positive_ok": true}` |
| `CA2-B_exact_math_witnesses` | `PASS` | `{"tolerance": 1e-10}` |
| `CA2-C_clean_acquisition_and_retention` | `PASS` | `{"clean_b_max_relF_le_1e7": true, "stateful_retention_and_denials_ok": true}` |
| `CA2-D_noise_and_geometry_cells_complete` | `PASS` | `{"primary": 12, "stress": 11}` |
| `CA2-E_uncertainty_and_det_zero_violations` | `PASS` | `{"deterministic_violations": 0, "gaussian_empirical_meets_claim_criteria": false, "gaussian_issued_fraction": 0.2, "gaussian_uncond_wilson95": [0.1699473686822437, 0.23386965192597675]}` |
| `CA2-F_equal_budget_audits_and_causal_forks` | `PASS` | `{"causal_forks": 720, "primary_audit_worlds": 480, "stress_worlds": 240}` |
| `CA2-G_integration_and_cost_ledger_complete` | `PASS` | `{"trajectories_per_policy": 720, "worlds": 6}` |
| `CA2-H_reproducibility_and_resources` | `PASS` | `{"conservative_process_tree_peak_mib": 77.992, "freeze_drift_count": 0, "priority_verified": true, "pycache_count": 0, "tree_peak_under_2gib": true}` |

## Hypothesis Scorecard (`CA2-H1..CA2-H8`)

- **`CA2-H1_reciprocal_beats_isolated_clean_and_moderate_noise`:** `SUPPORTED`
- **`CA2-H2_inherited_error_dominates_under_ill_conditioning`:** `NOT_SUPPORTED`
- **`CA2-H3_gaussian_cert_calibration_criteria`:** `NOT_SUPPORTED`
- **`CA2-H4_weak_audit_beats_random_and_strong_k30_k100`:** `SUPPORTED`
- **`CA2-H5_execution_does_not_guarantee_teaching_competence`:** `SUPPORTED`
- **`CA2-H6_matched_weak_perturbation_exceeds_strong_perturbation`:** `SUPPORTED`
- **`CA2-H7_governed_f5_adaptive_defer_and_audit_economy`:** `SUPPORTED`
- **`CA2-H8_direct_only_full_d_beats_unaudited_high_kappa_but_pays_d_audits`:** `SUPPORTED`

## Primary Artifact Index

- Instrument & ABI: `PUBLIC-CONTINUOUS-ACQUISITION-ABI.md`, `STATEFUL-BRIDGE-ADMISSION-VERIFIER.json`, `LEARNER-EVALUATOR-ISOLATION-RECEIPTS.jsonl`
- Freeze & DEV: `DEV-CALIBRATION-REPORT.json`, `DEV-CALIBRATION-DIFF.md`, `FROZEN-EXPERIMENTAL-DESIGN.json`, `CA02-CASE-REGISTRY.json`
- Mathematics & Benchmarks: `STAGE-A-WITNESS-VERIFICATION.json`, `CONTINUOUS-ACQUISITION-BENCHMARKS.json`, `CERTIFIED-SPECTRAL-BOUNDS.json`, `EQUAL-BUDGET-AUDIT-BENCHMARKS.json`, `CAUSAL-ENABLING-FORK-RECEIPTS.json`, `GOVERNANCE-PARETO-FRONTIER.json`
- Closeout & Counterexamples: `CA02-COUNTEREXAMPLES-AND-BOUNDARIES.md`, `CA02-GATES-AND-HYPOTHESES.json`, `CA02-EXECUTION-RESOURCE-LEDGER.json`, `CA02-REPRODUCIBILITY-VERIFICATION.json`, `SCIENTIST-1-HANDOFF-AND-CA3-QUESTIONS.md`
