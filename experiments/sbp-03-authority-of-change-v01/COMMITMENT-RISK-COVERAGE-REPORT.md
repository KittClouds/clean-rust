# Computational Arbitration: Risk, Utility & Coverage (`Stage C`)

Evaluated across disjoint DEV seeds (`N = 120` paired episodes/utility config) using identical public inputs (`C5_unified_calibrated` vs separated `C6/C8` & `C9_bounded_evidence_req`):

| Utility Contract | Mechanism | Harm Rate + 95% CI | Expected Utility | Brier | Commit Cov | Cond Risk |
|---|---|---:|---:|---:|---:|---|
| U_sym_B1_C1_p0.50 | C1_always_commit | 0.7833 [0.7167, 0.8502] | -0.5667 | 0.7678 | 1.0000 | 0.783333 |
| U_sym_B1_C1_p0.50 | C2_never_commit | 0.0000 [0.0000, 0.0000] | 0.0000 | 0.2124 | 0.0000 | None |
| U_sym_B1_C1_p0.50 | C3_raw_score_thresh | 0.4417 [0.3500, 0.5252] | -0.2250 | 0.3066 | 0.6583 | 0.670886 |
| U_sym_B1_C1_p0.50 | C4_top2_margin | 0.2417 [0.1667, 0.3167] | -0.0250 | 0.0465 | 0.4583 | 0.527273 |
| U_sym_B1_C1_p0.50 | C5_unified_calibrated | 0.0000 [0.0000, 0.0000] | 0.2167 | 0.0058 | 0.2167 | 0.0 |
| U_sym_B1_C1_p0.50 | C6_indep_IV_gates | 0.2417 [0.1667, 0.3167] | -0.0250 | 0.2022 | 0.4583 | 0.527273 |
| U_sym_B1_C1_p0.50 | C7_joint_calibrated | 0.2417 [0.1667, 0.3167] | -0.0250 | 0.2022 | 0.4583 | 0.527273 |
| U_sym_B1_C1_p0.50 | C8_indep_IVF_feasibility | 0.0000 [0.0000, 0.0000] | 0.2167 | 0.0465 | 0.2167 | 0.0 |
| U_sym_B1_C1_p0.50 | C9_bounded_evidence_req | 0.0000 [0.0000, 0.0000] | 0.4007 | 0.0375 | 0.4167 | 0.0 |
| U_asym_B1_C3_p0.75 | C1_always_commit | 0.8167 [0.7500, 0.8833] | -2.2667 | 0.8004 | 1.0000 | 0.816667 |
| U_asym_B1_C3_p0.75 | C2_never_commit | 0.0000 [0.0000, 0.0000] | 0.0000 | 0.1798 | 0.0000 | None |
| U_asym_B1_C3_p0.75 | C3_raw_score_thresh | 0.2750 [0.2079, 0.3500] | -0.6500 | 0.2798 | 0.4500 | 0.611111 |
| U_asym_B1_C3_p0.75 | C4_top2_margin | 0.2667 [0.1998, 0.3419] | -0.6167 | 0.0392 | 0.4500 | 0.592593 |
| U_asym_B1_C3_p0.75 | C5_unified_calibrated | 0.0000 [0.0000, 0.0000] | 0.1833 | 0.0060 | 0.1833 | 0.0 |
| U_asym_B1_C3_p0.75 | C6_indep_IV_gates | 0.2667 [0.1998, 0.3419] | -0.6167 | 0.2093 | 0.4500 | 0.592593 |
| U_asym_B1_C3_p0.75 | C7_joint_calibrated | 0.2667 [0.1998, 0.3419] | -0.6167 | 0.2093 | 0.4500 | 0.592593 |
| U_asym_B1_C3_p0.75 | C8_indep_IVF_feasibility | 0.0000 [0.0000, 0.0000] | 0.1833 | 0.0392 | 0.1833 | 0.0 |
| U_asym_B1_C3_p0.75 | C9_bounded_evidence_req | 0.0000 [0.0000, 0.0000] | 0.0997 | 0.0350 | 0.1083 | 0.0 |

## Hypothesis `H07` Separation Test (`C8_indep_IVF_feasibility` vs Matched `C5_unified_calibrated`)
- `U_sym_B1_C1_p0.50`: `rel_harm_red = None`, `cov_diff = 0.0`, `passes_gate = True`.
- `U_asym_B1_C3_p0.75`: `rel_harm_red = None`, `cov_diff = 0.0`, `passes_gate = True`.
