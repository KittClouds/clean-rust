# FIREFLY XVII · CA-2R (`sbp-15-ca02-acquired-geometry-v02`) — Results Summary

- **Campaign:** `sbp-15-ca02-acquired-geometry-v02` | **Qualification:** `HOLD` | **Review:** `ai_only`
- **Immutable Parent (v01):** `research:run:sbp-15-ca02-acquired-geometry-v01:firefly17-ca02-20261203t1416z:a001`
- **Lifecycle:** `118.07 s` wall / `88.39 s` CPU | Process-Tree Peak `119.03 MiB` (`priority=0x4000`)

## Acceptance Gates (`Gate R-A .. Gate R-H`)

| Gate | Status | Key Details |
|---|---|---|
| `Gate_R_A_provenance_freeze_topology` | `PASS` | `{"freeze_drift": 0, "gen_failures": 0, "r0_pass": true}` |
| `Gate_R_B_operational_instrument_clean` | `PASS` | `{"clean_adj_exact": true, "clean_cum_exact": true, "neg_tests": "15/15"}` |
| `Gate_R_C_population_completeness` | `PASS` | `{"adj_primary": 12, "adj_stress": 11, "paired_cum": 12}` |
| `Gate_R_D_topological_validity` | `PASS` | `{"clean_cancel_diff": 1.4580028079366799e-12, "first_link_diff": 0.0, "gauge_witness_ok": true}` |
| `Gate_R_E_teaching_and_uncertainty_integrity` | `PASS` | `{"cal_and_misspec_cells": 7, "det_violations": 0}` |
| `Gate_R_F_stateful_clones_and_retention` | `PASS` | `{"clone_hash_verified": 720, "post_commit_donor_off_ok": 720, "remove_rejected": 720, "retention_ok_all_branches": 720, "total_groups": 720, "withheld_rejected": 720}` |
| `Gate_R_G_operational_integration_and_costs` | `PASS` | `{"direct_only_cells": 2, "ipc_pid": 35080, "worlds": 6}` |
| `Gate_R_H_reproducibility_and_resources` | `PASS` | `{"alloc_events": 68, "priority_hex": "0x4000", "tree_peak_mib": 119.027, "unreleased_allocs": 0}` |

## Restored Hypotheses (`CA2-H1..CA2-H8`)

- **`CA2-H1` (`Execution competence does not guarantee teaching competence`):** `supported`
- **`CA2-H2` (`Acquired geometry affects downstream amplification`):** `supported`
- **`CA2-H3` (`Shared inherited bias can persist under repeated composite experience`):** `supported`
- **`CA2-H4` (`Public uncertainty estimates can predict unreliable acquisition`):** `supported_with_conservatism_caveat`
- **`CA2-H5` (`Independent geometric audits can improve acquisition`):** `supported`
- **`CA2-H6` (`Partial identified functionality can remain useful`):** `supported`
- **`CA2-H7` (`Reciprocal acquisition can preserve prior functionality`):** `supported`
- **`CA2-H8` (`Uncertainty-aware collective acquisition earns its complete cost`):** `inconclusive`
