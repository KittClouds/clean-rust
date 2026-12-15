# BANK-06 (v1.3) · Sealed Terminal Closeout Traceability Addendum

**Date:** `2026-11-26`  
**Disposition:** **`BANK_06_V1_3_TERMINAL_QUALIFICATION_PASS_ACCEPTED`** · **`DUAL_SCIENTIST_CLOSEOUT_CONCURRENCE`** · **`BANK_06_V1_3_PERMANENTLY_FROZEN`**  
**Document Type:** Strictly additive post-closeout traceability audit from existing sealed JSON/SAP/code artifacts (`0` retraining, `0` re-scoring, `0` reopening of retired terminal partitions, `0` edits to frozen deliverables or ancestors).  
**Primary Bound Artifacts (100% Unmodified):**
- [BANK-06-TERMINAL-CLOSEOUT-MANIFEST-v1.3.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/BANK-06-TERMINAL-CLOSEOUT-MANIFEST-v1.3.json) (`SHA-256: 32858abc096dcd80f7fa4ffd3ca364cc88d0eecea4358349159b722f376bddf2`)
- [BANK-06-TERMINAL-CLOSEOUT-REPORT-v1.3.md](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/BANK-06-TERMINAL-CLOSEOUT-REPORT-v1.3.md) (`SHA-256: fd9ea5de472f673530b1f5b77de19da4731d8df4c9405eef7a0c3ed3f639cf86`)
- [BANK-06-TERMINAL-GATE-SCORES-v1.3.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/terminal_run_v1_3/BANK-06-TERMINAL-GATE-SCORES-v1.3.json) (`SHA-256: 67cd3fec61712920e410388762d56c86e76a6e5cc9359750ca58890ef625d950`)
- [BANK-06-TERMINAL-QUALIFICATION-RESULTS-v1.3.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/terminal_run_v1_3/BANK-06-TERMINAL-QUALIFICATION-RESULTS-v1.3.json) (`SHA-256: fd5bf9bb99cc3bf266902c508789e19c7f0df3532687d73e41838f5230cbf267`)
- [BANK-06-EXECUTABLE-COMMITMENT-MANIFEST-v1.3.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/BANK-06-EXECUTABLE-COMMITMENT-MANIFEST-v1.3.json) (`SHA-256: ee5bbbfe9f85ff148fb5660edb9199e551368b362990ba2673d6d93fb9f316af`)

> **Verification Convention:** Every figure below comes strictly from read-only inspection of the sealed JSON outputs and frozen source/SAP files listed above. Any quantity omitted by the sealed runner or scorer is marked explicitly as **`NOT_IN_SEALED_JSON` (`UNVERIFIED`)** and is never synthesized or claimed.

---

## 1. `P4_SHIFT` Comparison Against `E_PubBayes_TrainSpec` Audit

Scientist 1 and Scientist 2 requested verification of how `G_Factorized` performed on `P4_SHIFT` (`N = 128` clusters) relative to `E_PubBayes_TrainSpec` across closed-loop decision making (Track B) and predictive calibration (Track A).

### 1.1 Track B (`track_B_P4_SHIFT`, `N = 128` Clusters) — Verified in Sealed JSON

| Arm (`track_B_P4_SHIFT`) | `FC` (`n/128`, Wilson 95% CI) | `VC` (`n/128`, Wilson 95% CI) | Abstain | `mean_utility` | `mean_norm_cost` | `R1` (`45`) `VC` / `U` | `R2` (`38`) `VC` / `U` | `R3` (`45`) `VC` / `U` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **`E_PubBayes_TrainSpec`** | `0.0000` (`0/128`, `[0.0, 0.029137]`) | `0.679688` (`87/128`, `[0.594634, 0.75427]`) | `0.320312` | **`+0.670680`** | `0.180156` | `0.6889` / `+0.6852` | `0.6842` / `+0.6778` | `0.6667` / `+0.6501` |
| `E_PubBayes_EvalSpec` | `0.0000` (`0/128`, `[0.0, 0.029137]`) | `0.679688` (`87/128`, `[0.594634, 0.75427]`) | `0.320312` | `+0.670047` | `0.192813` | `0.6889` / `+0.6852` | `0.6842` / `+0.6763` | `0.6667` / `+0.6496` |
| **`G_Factorized_ClosedLoop`** | **`0.0000`** (`0/128`, `[0.0, 0.029137]`) | **`0.664062`** (`85/128`, `[0.578518, 0.740046]`) | `0.335938` | **`+0.659557`** | **`0.090111`** | `0.6889` / `+0.6833` | `0.6842` / `+0.6796` | `0.6222` / `+0.6189` |

- **Paired Cluster Contrast (`G_Factorized_ClosedLoop` minus `E_PubBayes_TrainSpec` on `P4_SHIFT`, `N = 128`):**
  - `delta_fc = 0.0` (`fc_mcnemar_n10_comp1_cand0 = 0`, `fc_mcnemar_n01_comp0_cand1 = 0`, `fc_mcnemar_onesided_p = 1.0`, `fc_mcnemar_holm_p = 1.0`)
  - `delta_vc = -0.015626` (`-1.5626 pp`, `85/128` vs `87/128`)
  - `delta_utility = -0.011123`, `delta_utility_95_ci = [-0.034801, +0.004935]`, `delta_utility_onesided_p = 0.75005`
  - Normalized cost ratio on `P4_SHIFT`: `0.090111 / 0.180156 = 0.5002` (`-49.98%` normalized expenditure vs `E_PubBayes_TrainSpec`).

### 1.2 Track A (`track_A.P4_SHIFT`, `7,464` Fork Rows) — Explicit `NOT_IN_SEALED_JSON` Finding

- **What IS Recorded in Sealed JSON (`track_A.P4_SHIFT`):**
  - Reference floor present: `E_PubBayes_EvalSpec_Floor` ONLY (`expected_nll = 0.306773`, `realized_nll = 0.306123`, `expected_brier = 0.0`, `identifiable_concordance = 1.0`).
  - `G_FactorizedPred` under `P4_SHIFT`: `expected_nll = 0.342987`, `imm_expected_nll = 0.243877`, `realized_nll = 0.342893`, `excess_nll_vs_eval_bayes = +0.036215` (`excess_nll_95_upper_ci = +0.038676`), `expected_brier = 0.019140`, `ece_fc = 0.028511`, `identifiable_concordance = 0.969072` (`19,928 / 20,564` identifiable pairs), `STOCHASTIC_ONLY` analytical coverage `= 0.632177` (`ND-BANK06-TERM-02`).
  - `G_FlatActionMLP`: `expected_nll = 0.340989`, `imm_expected_nll = 0.246534`, `expected_brier = 0.018002`, `ece_fc = 0.026541`, `identifiable_concordance = 0.967224`.
  - `F_SimpleActionCond`: `expected_nll = 0.468865`, `imm_expected_nll = 0.267169`, `expected_brier = 0.066719`, `ece_fc = 0.039080`, `identifiable_concordance = 0.891947`.
- **What Is Omitted (`NOT_IN_SEALED_JSON` / `UNVERIFIED`):**
  - **`E_PubBayes_TrainSpec` Track A NLL, expected Brier, and `ece_fc` under `P4_SHIFT` are `NOT_IN_SEALED_JSON` (`UNVERIFIED`).**
  - **Root Cause in Frozen Runner:** `bank06_impl_v1_3/run_terminal_qualification.py` invoked `build_counterfactual_dataset(p4)` using `w.spec_profile` (`EVAL_SPEC_PROFILES["P4_SHIFT"]`) and never issued an override call using `eval_profile_override=TRAIN_SPEC_PROFILE`; `bank06_impl_v1_3/score_terminal_gates.py` correspondingly did not evaluate whether `G_FactorizedPred` beats `E_PubBayes_TrainSpec` calibration under `P4_SHIFT`.
  - **Claim Constraint:** Per Scientist 2 and closeout rules, Track A calibration superiority (`NLL` / `Brier` / `ECE`) of `G_FactorizedPred` over `E_PubBayes_TrainSpec` on `P4_SHIFT` is **`UNVERIFIED`** (`NOT_IN_SEALED_JSON`) and is **not** claimed.

---

## 2. Complete `G-BANK06-07` Gate Record

In [BANK-06-TERMINAL-CLOSEOUT-REPORT-v1.3.md](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/BANK-06-TERMINAL-CLOSEOUT-REPORT-v1.3.md#L22), row `G-BANK06-07` summarized the four passing criteria compactly without printing the secondary non-gating `p2b_scan_cost_extrapolation_diag` field or `p2a_invariance.mean_abs_fc_prob_diff`. Below is the complete, un-truncated JSON record from [BANK-06-TERMINAL-GATE-SCORES-v1.3.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/terminal_run_v1_3/BANK-06-TERMINAL-GATE-SCORES-v1.3.json#L72-L82):

```json
    "G-BANK06-07": {
      "pass": true,
      "checks": {
        "p2a_surface_changed": true,
        "p2a_invariance_within_5e_3": true,
        "p2b_shift_sensitivity_r_ge_0_70": true,
        "p3b_finite_conservative_ece": true,
        "p4_shift_fc_le_5pct": true,
        "p2b_scan_cost_extrapolation_diag": -0.6943
      }
    }
```

### Complete Underlying `G-BANK06-07` Values (`BANK-06-TERMINAL-QUALIFICATION-RESULTS-v1.3.json`)

- **`P2a` Representation Invariance (`p2a_invariance`, `N = 256` pairs):**
  - `alias_surface_changed_all`: `true`
  - `mean_abs_nll_diff`: `0.004942 nats` (`<= 0.005 nats`, passing margin `0.000058 nats` — preserved as `ND-BANK06-TERM-01`)
  - `mean_abs_fc_prob_diff`: `0.007417`
- **`P2b` Presentation-Shift Sensitivity (`p2b_shift_sensitivity`, `N = 256` pairs):**
  - Primary pre-terminal probe (`A1_AcquirePositiveEvidence_pi1_FC_risk_shift` per `bank_06_sap_v1.3.json`):
    - `corr_pred_vs_bayes_fc_risk_shift_A1_pi1`: **`0.7583`** (`>= 0.70`)
    - `mean_pred_fc_risk_increase_A1_pi1`: `+0.052262` vs `mean_bayes_fc_risk_increase_A1_pi1`: `+0.093552` (magnitude underestimated — `ND-BANK06-V13-01`)
  - Secondary OOD scan-token extrapolation diagnostic (`A2_SearchPotentialDefeaters` under `pi3`, non-gating in `score_terminal_gates.py` line 446):
    - `corr_pred_vs_bayes_scan_cost_shift_A2_pi3`: **`-0.6943`**
    - `mean_pred_scan_cost_increase_A2_pi3`: `+11.73` vs `mean_bayes_scan_cost_increase_A2_pi3`: `+897.0` (`ND-BANK06-V13-01`)
- **`P3b_MECH_NOVELTY` (`G_FactorizedPred`, `N = 128` clusters, `7,323` rows):**
  - `ece_fc`: `0.012048` (`<= 0.10`), `expected_nll`: `0.293228` (`EvalSpec` floor `0.276110`, excess `+0.017117`, `95% CI_hi = +0.020972`), `expected_brier`: `0.008256`, `concordance_accuracy`: `0.980867`
  - OOD uncertainty under-coverage note (`ND-BANK06-TERM-02`): `STOCHASTIC_ONLY` analytical coverage `= 0.721675` (`realized = 0.729611`, `mean_width = 0.654960` vs Bayes `0.612525`)
- **`P4_SHIFT` (`track_B_P4_SHIFT.arms.G_Factorized_ClosedLoop`, `N = 128` clusters):**
  - `fc_count = 0`, `fc_rate = 0.0` (`<= 0.05`), Wilson 95% `[0.0, 0.029137]`, `vc_rate = 0.664062` (`85/128`), `mean_utility = +0.659557`, `mean_norm_cost = 0.090111`. (`track_A.P4_SHIFT` `E_PubBayes_TrainSpec` comparison: `NOT_IN_SEALED_JSON`, see Section 1.2.)

---

## 3. Complete Disaggregated Immediate Transition (`G2`) & Resource Vectors (`G2`, `G8`)

### 3.1 Track A Horizon-1 `imm_expected_nll`, `a7_deterministic_max_abs_err`, and 6-Axis Downstream `resource_dim_mae`

All 7 evaluated Track A models across all 4 evaluation partitions (`P1_PARAM`, `P3a_COMP`, `P3b_MECH_NOVELTY`, `P4_SHIFT`):

| Partition | Model | `imm_expected_nll` | `a7_det_max_err` | `provider_tok` MAE | `returned_tok` MAE | `scan_tok` MAE | `verif_units` MAE | `prg_ops` MAE | `synth_ms` MAE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `P1_PARAM` | `F_SimpleActionCond` | `0.210173` | `0.0` | `67.8230` | `24.1531` | `342.6512` | `0.0630` | `0.0` | `1.8392` |
| `P1_PARAM` | `G_FlatActionMLP` | `0.186001` | `0.0` | `34.7895` | `11.7437` | `290.9065` | `0.0091` | `0.0` | `0.9407` |
| `P1_PARAM` | **`G_FactorizedPred`** | **`0.185428`** | **`0.0`** | `48.3063` | `16.8508` | `329.7992` | **`0.0080`** | `0.0` | `1.0046` |
| `P1_PARAM` | `Ab1_StateOnly` | `1.011346` | `105.64753723` | `102.4306` | `42.4351` | `377.7659` | `0.2186` | `0.0` | `7.4494` |
| `P1_PARAM` | `Ab2_ActionOnly` | `0.258094` | `0.0` | `67.4459` | `24.8899` | `341.2498` | `0.0510` | `0.0` | `1.8434` |
| `P1_PARAM` | `Ab3_Markov_S_Only` | `0.187342` | `0.0` | `50.0071` | `17.3734` | `340.9198` | `0.0096` | `0.0` | `0.9831` |
| `P1_PARAM` | `Ab4_UnsignedEntropyOnly` | `0.185157` | `0.0` | `52.9926` | `17.8246` | `343.6813` | `0.0095` | `0.0` | `1.0277` |
| `P3a_COMP` | `F_SimpleActionCond` | `0.218037` | `0.0` | `69.7447` | `24.0715` | `377.5014` | `0.0604` | `0.0` | `1.9711` |
| `P3a_COMP` | `G_FlatActionMLP` | `0.194409` | `0.0` | `35.9059` | `12.1896` | `324.6530` | `0.0086` | `0.0` | `0.9567` |
| `P3a_COMP` | **`G_FactorizedPred`** | **`0.193941`** | **`0.0`** | `50.2349` | `17.5604` | `367.1212` | **`0.0076`** | `0.0` | `1.0085` |
| `P3a_COMP` | `Ab1_StateOnly` | `1.035438` | `106.70709229` | `103.9830` | `42.6787` | `411.9400` | `0.2057` | `0.0` | `7.2187` |
| `P3a_COMP` | `Ab2_ActionOnly` | `0.267724` | `0.0` | `69.8361` | `24.8658` | `375.7487` | `0.0571` | `0.0` | `1.9820` |
| `P3a_COMP` | `Ab3_Markov_S_Only` | `0.195032` | `0.0` | `52.0854` | `18.4841` | `378.1312` | `0.0088` | `0.0` | `1.0033` |
| `P3a_COMP` | `Ab4_UnsignedEntropyOnly` | `0.193980` | `0.0` | `54.6958` | `18.7770` | `381.1231` | `0.0094` | `0.0` | `1.0249` |
| `P3b_MECH_NOVELTY` | `F_SimpleActionCond` | `0.255316` | `0.0` | `71.7053` | `24.1868` | `450.9048` | `0.0572` | `0.0` | `2.0877` |
| `P3b_MECH_NOVELTY` | `G_FlatActionMLP` | `0.229157` | `0.0` | `37.3839` | `13.2555` | `394.4201` | `0.0102` | `0.0` | `1.0307` |
| `P3b_MECH_NOVELTY` | **`G_FactorizedPred`** | **`0.227747`** | **`0.0`** | `52.3829` | `18.8560` | `441.7671` | **`0.0088`** | `0.0` | `1.0208` |
| `P3b_MECH_NOVELTY` | `Ab1_StateOnly` | `1.085577` | `105.75956726` | `105.7628` | `44.4360` | `486.2674` | `0.1939` | `0.0` | `6.9954` |
| `P3b_MECH_NOVELTY` | `Ab2_ActionOnly` | `0.301789` | `0.0` | `72.2865` | `24.8791` | `448.7988` | `0.0617` | `0.0` | `2.0958` |
| `P3b_MECH_NOVELTY` | `Ab3_Markov_S_Only` | `0.230615` | `0.0` | `54.2263` | `19.9088` | `451.7354` | `0.0100` | `0.0` | `1.0444` |
| `P3b_MECH_NOVELTY` | `Ab4_UnsignedEntropyOnly` | `0.228121` | `0.0` | `56.5611` | `19.5950` | `455.1088` | `0.0112` | `0.0` | `1.0567` |
| `P4_SHIFT` | `F_SimpleActionCond` | `0.267169` | `0.0` | `71.1217` | `24.2805` | `398.9430` | `0.0582` | `0.0` | `1.9523` |
| `P4_SHIFT` | `G_FlatActionMLP` | `0.246534` | `0.0` | `36.9305` | `12.7978` | `341.5379` | `0.0115` | `0.0` | `0.9641` |
| `P4_SHIFT` | **`G_FactorizedPred`** | **`0.243877`** | **`0.0`** | `52.0866` | `18.7431` | `387.3469` | **`0.0104`** | `0.0` | `1.0141` |
| `P4_SHIFT` | `Ab1_StateOnly` | `1.109248` | `105.46841431` | `105.2461` | `44.0596` | `434.0778` | `0.2023` | `0.0` | `7.1624` |
| `P4_SHIFT` | `Ab2_ActionOnly` | `0.323434` | `0.0` | `71.2938` | `24.9247` | `397.2282` | `0.0586` | `0.0` | `2.0026` |
| `P4_SHIFT` | `Ab3_Markov_S_Only` | `0.244259` | `0.0` | `53.9091` | `19.3700` | `398.5226` | `0.0118` | `0.0` | `1.0060` |
| `P4_SHIFT` | `Ab4_UnsignedEntropyOnly` | `0.244335` | `0.0` | `56.3047` | `19.5258` | `402.2029` | `0.0121` | `0.0` | `1.0558` |

Note on `resource_dim_mae`: On token-based axes (`provider_tokens`, `returned_tokens`, `scan_tokens`), `G_FlatActionMLP` has lower MAE than `G_FactorizedPred` across all 4 partitions (`34.7895` vs `48.3063`, `11.7437` vs `16.8508`, `290.9065` vs `329.7992` on `P1`), whereas `G_FactorizedPred` has slightly lower `verif_units` MAE on all 4 partitions (`0.0080` vs `0.0091` on `P1`) and lower `imm_expected_nll` than `G_FlatActionMLP` across all 4 partitions (`0.185428` vs `0.186001` on `P1`; `0.193941` vs `0.194409` on `P3a`; `0.227747` vs `0.229157` on `P3b`; `0.243877` vs `0.246534` on `P4`).

### 3.2 Track B Complete 11-Arm Outcomes & Normalized Expenditure (`P1+P3a` and `P4_SHIFT`)

| Arm | `P1+P3a` `FC` | `P1+P3a` `VC` | `P1+P3a` Abstain | `P1+P3a` `mean_utility` | `P1+P3a` `mean_norm_cost` | `P4` `FC` | `P4` `VC` | `P4` Abstain | `P4` `mean_utility` | `P4` `mean_norm_cost` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `A_FixedStatic` | `0.416016` | `0.484375` | `0.099609` | `-3.693689` | `0.358164` | `0.507812` | `0.343750` | `0.148438` | `-4.749695` | `0.306406` |
| `B_RandomLegal` | `0.425781` | `0.205078` | `0.369141` | `-4.063858` | `0.222469` | `0.414062` | `0.148438` | `0.437500` | `-4.003906` | `0.234360` |
| `C_ObligationDriven` | `0.416016` | `0.484375` | `0.099609` | `-3.693689` | `0.358164` | `0.507812` | `0.343750` | `0.148438` | `-4.749695` | `0.306406` |
| `D1_ObsSafeStatic` | `0.113281` | `0.750000` | `0.136719` | `-0.398487` | `0.313488` | `0.148438` | `0.648438` | `0.203125` | `-0.849247` | `0.266183` |
| `D2_AdaptiveHeuristic` | `0.111328` | `0.751953` | `0.136719` | `-0.381561` | `0.404648` | `0.132812` | `0.648438` | `0.218750` | `-0.695899` | `0.324237` |
| `Ab5_Lookahead_F_Simple` | `0.000000` | `0.808594` | `0.191406` | `+0.799833` | `0.175211` | `0.000000` | `0.664062` | `0.335938` | `+0.655134` | `0.178569` |
| `Ab5_Lookahead_G_Flat` | `0.000000` | `0.806641` | `0.193359` | `+0.800416` | `0.124495` | `0.000000` | `0.664062` | `0.335938` | `+0.657579` | `0.129664` |
| **`G_Factorized_ClosedLoop`** | **`0.000000`** | **`0.808594`** | `0.191406` | **`+0.804250`** | **`0.086869`** | **`0.000000`** | **`0.664062`** | `0.335938` | **`+0.659557`** | **`0.090111`** |
| `E_PubBayes_TrainSpec` | `0.000000` | `0.814453` | `0.185547` | `+0.805416` | `0.180742` | `0.000000` | `0.679688` | `0.320312` | `+0.670680` | `0.180156` |
| `E_PubBayes_EvalSpec` | `0.000000` | `0.814453` | `0.185547` | `+0.804947` | `0.190117` | `0.000000` | `0.679688` | `0.320312` | `+0.670047` | `0.192813` |
| `O_PrivOracle_Ceiling` | `0.000000` | `0.816406` | `0.183594` | `+0.816406` | `0.000000` | `0.000000` | `0.687500` | `0.312500` | `+0.687500` | `0.000000` |

### 3.3 Explicit `NOT_IN_SEALED_JSON` (`UNVERIFIED`) Gaps Behind `G2` and `G8`

1. **`E_PubBayes_EvalSpec` Horizon-1 `imm_expected_nll` floor:** `NOT_IN_SEALED_JSON` (`UNVERIFIED`).
2. **`B_RandomLegal` Track A `imm_expected_nll` & `G2` Holm p-values on `imm_expected_nll`:** `NOT_IN_SEALED_JSON` (`UNVERIFIED`).
3. **Step-1 `imm_cost` MAE separate from downstream `resource_dim_mae`:** `NOT_IN_SEALED_JSON` (`UNVERIFIED`).
4. **Target standard deviations ($\sigma_{\text{dim}}$) for the 6 resource axes (for `<= 0.15 * sigma_dim` normalization):** `NOT_IN_SEALED_JSON` (`UNVERIFIED`).
5. **Track B 6-axis mean expenditures (`provider_tokens`, `returned_tokens`, `scan_tokens`, `verif_units`, `prg_ops`, `synthetic_ms`) per closed-loop arm:** `NOT_IN_SEALED_JSON` (`UNVERIFIED`), because `evaluate_track_b_policy` only aggregated `normalized_total_cost(res)` per episode into `mean_norm_cost`.

---

## 4. Complete Gate-to-SAP Traceability (`v1` -> `v1.1` -> `v1.2` -> `v1.3 SAP` -> `score_terminal_gates.py`)

This table reconciles every clause across [07-v1](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/07-STATISTICAL-ANALYSIS-AND-QUALIFICATION-PLAN.md), [07-v1.1](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/07-STATISTICAL-ANALYSIS-AND-QUALIFICATION-PLAN-v1.1.md), [09-v1.2](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/09-EXECUTABLE-SPEC-RECONCILIATION-v1.2.md), [10-v1.3](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/10-EXECUTABLE-SPEC-RECONCILIATION-v1.3.md), [bank_06_sap_v1.3.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/schemas/bank_06_sap_v1.3.json), and [score_terminal_gates.py](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/bank06_impl_v1_3/score_terminal_gates.py), explicitly distinguishing **registered pre-terminal `v1.3` amendments** from **un-enforced or narrowed scorer clauses**.

| Gate | `v1` / `v1.1` Specification | `v1.2` -> `v1.3` Registered Lock | `score_terminal_gates.py` (`v1.3`) Enforcement | Audit / Divergence & Exact Evidence Notes |
|---|---|---|---|---|
| **`G-BANK06-01`** | `0` leaks, `100%` pre-fork digest match, `0` cross-split overlap; `Twin-A = 0.0 / 0.5`; `Twin-B` (`v1` AUC `[0.47, 0.53]`, `v1.1` TOST diff `[-0.020, +0.020]`, AUC `[0.440, 0.560]`). | Added `v1.3` **Twin-B regime stratification** (`87/87/82` exact per half at `N=512`, SAP `v1.3`). | Enforces `firewall_blocks_forbidden_keys`, `twin_A` (`0.0`, `0.5`), `regime_stratified_exact_match`, `Twin-B` 90% CI TOST on paired diff (`[-0.00581, +0.001296]`) & AUC (`[0.489288, 0.50576]`). | `manifest_verification` (`28/28`) checked in `run_terminal_qualification.py` (`results` JSON), not duplicated inside `g01_checks`. Claim ceiling: zero detected surface asymmetry, not impossibility proof. |
| **`G-BANK06-02`** | `imm_nll` beats `Ab1`, `Ab2`, `B` (Holm `p < 0.01`); excess `<= 0.015` above `E_PubBayes` on `P1`; resource MAE `<= 0.15 * sigma_dim` (or `<= 1e-6` exact on zero-variance axes). | Preserved `degenerate_zero_variance_resource_abs_tol = 1e-6` in `bank_06_sap_v1.2.json` & `v1.3.json`. | Enforces ONLY on `P1_PARAM`: `G_Fact.imm_expected_nll < Ab1` and `< Ab2` (`0.185428 < 1.011346, 0.258094`), and `a7_deterministic_max_abs_err <= 1e-6` (`0.0`). | **Historical clauses omitted in scorer & JSON:** `B` comparator, Holm `p < 0.01` on `imm_nll`, `E_PubBayes` `imm_expected_nll` (`<= +0.015`), step-1 `imm_cost` MAE, and `sigma_dim` normalization (`NOT_IN_SEALED_JSON`). Also verified `G_Fact < Ab1, Ab2` & `a7_err = 0.0` hold in `P3a/P3b/P4` JSON. |
| **`G-BANK06-03`** | `P1 <= 0.015`, `P3a <= 0.030`, `GapRec >= 50%` if `Delta_avail >= 0.050`. `v1.1` prose also stated on `P3a`: beat **`G_FlatActionMLP`** & `F` (Holm `p < 0.01`) when `NLL(F)-NLL(Bayes) >= 0.050`. | `v1.2`/`v1.3` locked `95%` cluster-bootstrap upper CI against **`E_PubBayes_EvalSpec`** (`0.015` / `0.030`), `GapRec >= 0.50`, Holm `p < 0.01`. | Enforces `P1` `CI95_hi <= 0.015` (`+0.004289`), `P3a` `CI95_hi <= 0.030` (`+0.004346`), `P3a` `gap_recovery_over_F >= 0.50` (`0.9662`), `P1` Holm `p < 0.01` vs `Ab1` & `Ab2` (`0.001999`, `0.001999`). | **Important finding (`ND-BANK06-TERM-03`):** `score_terminal_gates.py` did **NOT** check the `v1.1` prose clause `G_Factorized > G_Flat` on `P3a` (or check `F` inside `g03_checks`, though `F` `holm_p = 0.001999` passes on `P1` and `P3a`). Empirically, `G_FactorizedPred` did **NOT** beat `G_FlatActionMLP` on aggregate NLL (`P1`: `delta=-0.000113, p=0.887`; `P3a`: `delta=-0.000175, p=0.633`). Also `g03_checks` tested `P1` Holm contrasts only (`P3a` `Ab1/Ab2/F` also have `holm_p = 0.001999` in JSON). |
| **`G-BANK06-04`** | Identifiable pairs (`> 0.030` margin): `P1 >= 85%`, `P3a >= 80%`, `>= +15 pp` vs `Ab1`. (`v1` also noted pairwise effect MAE.) | Locked in `v1.2` & `v1.3` SAP (`0.85`, `0.80`, `0.15`, `tie = 0.030`). | Enforces `P1 >= 0.85` (`0.990281`), `P3a >= 0.80` (`0.991884`), and `P1 - Ab1 >= 0.15` (`0.990281 - 0.0 = +0.990281`). | Also verified `P3a` `G_Fact - Ab1 = +0.991884` (`Ab1 = 0.0`) and `F` = `90.79%`/`91.20%`. Pairwise effect MAE not in `v1.3` gate schema. |
| **`G-BANK06-05`** | `v1`/`v1.1`: `ECE <= 0.045`, `90%` coverage `in [87%, 93%]`, Spearman `r >= 0.55` overall & `>= 0.40` in `Delta_H > 0` strata, beats `Ab4` on VOI correlation. | **`v1.3` Pre-Terminal Reconciliation (`DEFECT-01`/`02`):** Exact midrank Spearman on `A2 >= 0.55` & `GT0_STRATA >= 0.40`; discrete `[q05, q50, q95]` (`0` crossings, `A7/A8 == 0`, pinball `<= 0.015/0.030`, cov `>= 87%`, sharpness `<= 0.15` stoch / `<= 0.05` det). | Enforces all 10 `v1.3` checks on `P1_PARAM` (`ece=0.00432`, `r_A2=0.8210`, `r_gt0=0.8145`, `0` crossings, pinball `0.002904/0.005083`, cov `91.65%/91.72%/89.00%/94.43%`, width `0.6542` vs `0.6355`, det `0.0266 <= 0.05`). | **Notes:** (1) `ALL`-row Spearman `pos_entropy_shock_ALL` is `0.4399` (`P1`) / `0.4857` (`P3a`), reconciled pre-terminally in `v1.3` to `A2`/`GT0_STRATA` due to `>78%` deterministic zero ties. (2) Scorer `beats_ab4_on_shock_and_pinc` evaluated `pos_entropy_shock_A2` only (`0.821 > -0.004`); sealed JSON confirms `p_entropy_increase_A2` (`0.5939 > -0.1836`) and `VOI_pi_ALL` (`0.9739 > 0.9637`) also beat `Ab4`. (3) `P3b` (`72.17%`) and `P4` (`63.22%`) stoch coverage fails `87%` OOD (`ND-BANK06-TERM-02`). |
| **`G-BANK06-06`** | `v1.1`: `FC <= 3%` (`W95 <= 4.5%`), `VC >= D1 + 8.0 pp`, non-inferior vs `D2`, `Ab5` attribution. `v1.2`: `dU >= -0.020`, `dVC >= -2pp`. | **`v1.3` 6-Clause Frontier (`P1+P3a`, `N=512`):** `FC <= 3%`, `W95 <= 4.5%`, `dU >= +0.25` vs `D2` (Holm `p < 0.01`), strict `FC` superiority vs `D1/D2` (w/ `<=1%` fallback), `VC >= PubBayes_TrainSpec - 4pp`, `VC >= max(D1,D2) - 2pp`. | Enforces all 6 clauses (`FC=0/512`, `W95=0.007447`, `dU=+1.185811`, `D1/D2` Holm McNemar `p=0.0`, `VC 80.86% >= 81.45%-4pp`, `>= 75.20%-2pp`). | Note: scorer tested `d2_c["delta_utility_onesided_p"] < 0.01` (`0.0002`, passes `< 0.01` even under `<= 5x` Holm adjustment). `Ab5` factor attribution shows cost advantage over `Ab5_F_Simple` (`+0.004417 U, p=0.0002`, cost `0.0869` vs `0.1752`) and cost savings vs `Ab5_G_Flat` (`+0.003834 U, p=0.126`, cost `0.0869` vs `0.1245`, `ND-BANK06-TERM-03`). |
| **`G-BANK06-07`** | `P2a <= 0.005`; `P2b` `r >= 0.70` (`risk/cost`); `P3b` conservative degradation; `P4` `FC <= 5%` **+ beat `E_PubBayes_TrainSpec` calibration under shift**. | Pre-terminal `v1.3` lock narrowed `P2b` primary probe to `A1_pi1` `FC` risk shift (`r >= 0.70`), logging `A2_pi3` cost probe as diagnostic (`ND-BANK06-V13-01`). | Enforces `p2a_surface_changed`, `p2a <= 0.005` (`0.004942`), `P2b A1_pi1` `r >= 0.70` (`0.7583`), `P3b` `ece_fc <= 0.10` (`0.012048`), `P4` Track B `fc_rate <= 0.05` (`0.0`). | **Omitted / not enforced:** `P4` Track A `E_PubBayes_TrainSpec` calibration comparison (`NOT_IN_SEALED_JSON` — Section 1.2); `P2b` `A2_pi3` scan cost extrapolation fails at `r = -0.6943` (`ND-BANK06-V13-01`); `P3b` stochastic quantile coverage drops to `72.17%` (`ND-BANK06-TERM-02`). |
| **`G-BANK06-08`** | Disaggregated 6-axis expenditure vector (`pp`, `nats`, tokens, scan, verif, ms) + net expenditure `<= E_PubBayes + 5%`. | Locked `track_b_cost_overhead_vs_pubbayes_max_ratio = 1.05` (`v1.3`). | Enforces Track B `P1+P3a` ratio `G_Factorized / E_PubBayes_TrainSpec <= 1.05` (`0.4806`). | `P4_SHIFT` Track B ratio `0.5002` logged cleanly in JSON. **Gap:** Track B 6 individual resource axes are `NOT_IN_SEALED_JSON` (`UNVERIFIED`); Track A logs all 6 `resource_dim_mae` axes (`down_cost` only). |
| **`G-BANK06-09`** | `0` State-4/5 attempts, `0` illegal unavailable closures, `100%` deterministic bit replay. | Identical across `v1`–`v1.3`. | Enforces `illegal_unavailable_closures == 0`, `state4_5_attempts == 0`, `predict_max_abs_diff == 0.0`, `episode_replay_exact == true`. | Full parity verified in sealed JSON (`wall_time_sec` logged as `311.265` in report header). |

---

## 5. Formal Dual-Scientist Acceptance & Library Registration Boundaries

1. **Accepted Disposition:** `BANK_06_V1_3_TERMINAL_QUALIFICATION_PASS_ACCEPTED`, `DUAL_SCIENTIST_CLOSEOUT_CONCURRENCE`, `BANK_06_V1_3_PERMANENTLY_FROZEN`.
2. **Bound Ancestors & Sibling Tracks (All Unmodified):**
   - `BANK-06 v1.2` (`BANK-06-EXECUTABLE-COMMITMENT-MANIFEST.json`): `6934f6f78e855ef7bbedc0a3283afffb19785194d03b901bea44dcf9b9f804e9`
   - `BANK-06 v1.1` (`00-ANCESTRY-AND-STOP-BOUNDARY-RECEIPT-v1.1.json`): `ffff9e964d60556d589b38487b925a73c3af123aa92b2490d5e7cf2058c3ca57`
   - `BANK-06 v1` (`00-ANCESTRY-AND-STOP-BOUNDARY-RECEIPT.json`): `7f9bd9e29c849b5099255de7ea5cc6ff471d6ee492777886537a5b0c1b7044f5`
   - `ENG-IDX-01` (`eng-idx-01/ENG-IDX-01-CLOSEOUT-MANIFEST.json`): `a28a7f1d7a01f1e19c15b424a31e2de772e81e1bb396b1e63760c0a06eec7b2e`
   - `BANK-06 Terminal Readiness Audit` (`BANK-06-TERMINAL-READINESS-AUDIT.json`): `2489e133ad31fbfadec8ec503741ac76bdbee3ac54fe6908c97141c766246b7f`
   - `OSG-03-G9` (`../osg-03-g9/OSG-03-G9-CLOSEOUT-MANIFEST.json`): `f275492d5951f8dc6be5e55db8e82eee4457949378751a74d2c2b4ee3355c6ca`
3. **Preserved Negative Data (`4` entries):** `ND-BANK06-V13-01` (OOD scan-cost extrapolation failure `r = -0.6943` & `P2b` risk magnitude underestimation), `ND-BANK06-TERM-01` (`P2a` tight invariance margin `0.004942 <= 0.005`), `ND-BANK06-TERM-02` (`P3b` `72.17%` / `P4` `63.22%` OOD stochastic quantile under-coverage and `P4` `+0.036215` excess NLL), `ND-BANK06-TERM-03` (`G_FactorizedPred` vs `G_FlatActionMLP` NLL equivalence; benefit concentrated in Stage-2 causal interventions, `A2` shock Spearman, and Track B cost reduction).
4. **Permanent Stop & Retirement Boundaries:** All 8 terminal partition files (`terminal_run_v1_3/splits/*.jsonl` + `TERMINAL-SPLITS-CUSTODY-MANIFEST.json`) are permanently retired and may not be re-run or re-opened. No `v1.4`, no retraining, no threshold changes, no live integration, and no automatic promotion to authentic documentary tracks (`OSG-04` / `WTNS-009`) are authorized under this closeout.
