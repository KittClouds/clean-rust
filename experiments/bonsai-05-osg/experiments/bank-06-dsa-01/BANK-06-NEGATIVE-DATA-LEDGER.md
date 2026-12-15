# BONSAI-05 · BANK-06 (`DSA-01`) Negative-Data & Audit Ledger

**Experiment ID:** `BANK-06 (BONSAI-BANK-06 · DSA-01)`  
**Date:** `2026-11-26`  
**Disposition:**  
- `BANK_06_V1_3_EXECUTABLE_9_OF_9_PASS_PRESERVED`  
- `BANK_06_SPECIFICATION_COVERAGE_PARTIAL`  
- `BANK_06_TRACEABILITY_ADDENDUM_ACCEPTED`  
- `BANK_06_V1_3_PERMANENTLY_FROZEN`  
- `READY_FOR_LIBRARY_REGISTRATION_ONLY`

**Bound Artifacts (100% Unmodified):**
- Terminal closeout manifest: [BANK-06-TERMINAL-CLOSEOUT-MANIFEST-v1.3.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/BANK-06-TERMINAL-CLOSEOUT-MANIFEST-v1.3.json) (`SHA-256: 32858abc096dcd80f7fa4ffd3ca364cc88d0eecea4358349159b722f376bddf2`)
- Additive Markdown traceability receipt: [BANK-06-TERMINAL-CLOSEOUT-ADDENDUM-v1.3.md](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/BANK-06-TERMINAL-CLOSEOUT-ADDENDUM-v1.3.md) (`SHA-256: b6364428830dd13054ed0a40fef1fbd33d088750f9c2960d2c00a32e2cf740a0`)
- Additive JSON traceability receipt: [BANK-06-TERMINAL-CLOSEOUT-ADDENDUM-v1.3.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/BANK-06-TERMINAL-CLOSEOUT-ADDENDUM-v1.3.json) (`SHA-256: 7a73dee9d44bf010f36220d58142598e9ad438a3c58a892973e3416315f9c822`)

---

## 1. Preserved Existing Negative-Data Entries (Verbatim from Closeout Report `v1.3`)

Per `BANK-06 · Final Traceability Acceptance`, the four original negative-data entries from [BANK-06-TERMINAL-CLOSEOUT-REPORT-v1.3.md](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/BANK-06-TERMINAL-CLOSEOUT-REPORT-v1.3.md#L71-L75) (`SHA-256: fd9ea5de472f673530b1f5b77de19da4731d8df4c9405eef7a0c3ed3f639cf86`) are preserved verbatim below:

- **`ND-BANK06-V13-01` (`P2b` Magnitude Underestimation & Cost Extrapolation Failure):** Under the **pre-terminally narrowed risk-only probe** (`A1_pi1`, registered pre-terminal amendment in SAP `v1.3`), `G_FactorizedPred` predicts risk ordering well (`r = 0.7583 >= 0.70`) while underestimating risk shift magnitude (`+5.23 pp` predicted vs `+9.36 pp` Bayes). On the secondary OOD scan-token extrapolation probe (`A2_pi3`, `1.4x known_total_tokens`), extrapolation fails (`r = -0.6943`, `+11.73` tokens predicted vs `+897.0` Bayes). **Passing `P2b` qualifies directional risk-shift sensitivity only, NOT general resource extrapolation.**
- **`ND-BANK06-TERM-01` (`P2a` Tight Margin):** `P2a` surface permutation (`alias_surface_changed_all = true`) yields `mean_abs_nll_diff = 0.004942 nats` (`mean_abs_fc_prob_diff = 0.007417`), clearing the `<= 0.005` bound by `0.000058 nats` due to residual shrinkage on unseen permuted tokens.
- **`ND-BANK06-TERM-02` (OOD Quantile Under-Coverage on `P3b`/`P4`):** While `P1` (`89.00%`) and `P3a` (`91.47%`) meet stochastic `[q05, q95]` coverage, uncalibrated shift under `P3b_MECH_NOVELTY` (`72.17%`) and `P4_SHIFT` (`63.22%`) drops stochastic interval coverage below `87%`, and `P4` Track A excess NLL increases to `+0.036215 nats`.
- **`ND-BANK06-TERM-03` (`G_Factorized` vs `G_Flat` & `Ab5` Differentiation):** On aggregate downstream NLL (`0.2742` vs `0.2741` on `P1`, `0.2562` vs `0.2560` on `P3a`) and Track B utility (`+0.8043` vs `+0.8004`, $p = 0.126$), `G_FactorizedPred` and `G_FlatActionMLP` perform equivalently. `G_FactorizedPred`'s benefit concentrates in Stage-2 transition sensitivity (`+0.0075`/`+0.0100` intervention loss), `A2` entropy-shock prediction (`0.821`/`0.838` vs `0.574`/`0.589`), and lower Track B execution cost (`0.087` vs `0.124` and vs `Ab5_F_Simple` `0.175`, utility `+0.0044`, $p = 0.0002$).

---

## 2. Methodological Negative-Data Entry Registered at Final Acceptance

### `ND-BANK06-AUDIT-01 — Specification-to-Scorer Coverage Gap`

- **Finding:** Cryptographic integrity (`28/28` pre-execution files verified exact against `ee5bbbfe9f85ff148fb5660edb9199e551368b362990ba2673d6d93fb9f316af`; `12/12` closeout deliverables verified against `32858abc096dcd80f7fa4ffd3ca364cc88d0eecea4358349159b722f376bddf2`) and deterministic gate execution (`9/9` passing predicates in `terminal_run_v1_3/BANK-06-TERMINAL-GATE-SCORES-v1.3.json`) did not establish complete enforcement of the registered scientific specification.
- **Rule:** Do not treat omitted predicates as passing predicates.
- **Future Protocol Mandate:** Future qualification protocols should require pre-terminal requirement-to-predicate traceability and deliberate failure-injection tests for each mandatory acceptance clause.

#### Registered Omitted Requirements, Unverified Measurements & Scorer Narrowings (`BANK_06_SPECIFICATION_COVERAGE_PARTIAL`)

| Item / Gate | Registered Clause (`v1` / `v1.1` / `v1.2` / `v1.3` SAP) | Actual Scorer / Runner Status | Registered Disposition Alongside Executable Pass |
|---|---|---|---|
| **`G-BANK06-07` (`P4_SHIFT` Track A vs `TrainSpec`)** | `v1.1` required beating `E_PubBayes_TrainSpec` calibration under shift (`NLL` / `Brier` / `ECE`). | `run_terminal_qualification.py` evaluated `P4_SHIFT` Track A only under `EVAL_SPEC_PROFILES["P4_SHIFT"]`; `score_terminal_gates.py` checked Track B `fc_rate <= 0.05` only. | **`NOT_IN_SEALED_JSON` (`UNVERIFIED`):** Track A `P4_SHIFT` shift-calibration comparison vs `E_PubBayes_TrainSpec` is unverified and unclaimed. (Track B `P4_SHIFT` vs `TrainSpec` IS verified: `0/128 FC`, `66.41%` vs `67.97% VC`, `-0.011123` utility `p=0.75005`, cost ratio `0.5002`.) |
| **`G-BANK06-03` (`P3a` `G_Factorized > G_Flat` & `P3a` Holm)** | `v1.1` prose required beating `G_FlatActionMLP` (Holm `p < 0.01`) on `P3a` when `NLL(F) - NLL(Bayes) >= 0.050`, plus Holm `p < 0.01` vs `F`, `Ab1`, `Ab2`. | `G_Factorized > G_Flat` was not encoded in `bank_06_sap_v1.2/v1.3.json` or `score_terminal_gates.py`; `g03_checks.beats_ab1_and_ab2_holm` checked `P1` vs `Ab1`/`Ab2` only. | **NOT_IN_SCORER / EMPIRICAL NON-SUPERIORITY ON NLL:** `G_FactorizedPred` did NOT beat `G_FlatActionMLP` on aggregate NLL (`P1` `delta = -0.000113, holm_p = 0.887056`; `P3a` `delta = -0.000175, holm_p = 0.632684` — `ND-BANK06-TERM-03`). Raw JSON confirms `P3a` `holm_p = 0.001999` vs `Ab1`/`Ab2`/`F`. |
| **`G-BANK06-02` (Horizon-1 & `6`-Axis Normalization)** | `imm_nll` beats `Ab1`, `Ab2`, `B` (Holm `p < 0.01`), `<= E_PubBayes + 0.015` on `P1`; resource MAE `<= 0.15 * sigma_dim` or `<= 1e-6` zero-var tol. | `score_terminal_gates.py` tested ONLY `imm_nll < Ab1, Ab2` on `P1_PARAM` and `a7_deterministic_max_abs_err <= 1e-6`. | **`NOT_IN_SEALED_JSON` (`UNVERIFIED`):** `E_PubBayes_EvalSpec` Horizon-1 `imm_expected_nll`, `B_RandomLegal` Track A `imm_expected_nll`, `G2` Holm p-values, step-1 `imm_cost` MAE, and per-axis $\sigma_{\text{dim}}$ were never recorded or gated. Also, on downstream token MAE, `G_FlatActionMLP` outperformed `G_FactorizedPred` across `P1..P4`. |
| **`G-BANK06-05` (`beats_ab4` Sub-Check & `ALL`-Row Shock)** | Beat `Ab4` on shock + `p_entropy_increase` + VOI; `ALL`-row Spearman originally proposed `>= 0.55`. | `score_terminal_gates.py` checked `pos_entropy_shock_A2 > Ab4` only (`ALL`-row `0.4399`/`0.4857` pre-terminally replaced by `A2`/`GT0_STRATA`). | **SCORER NARROWING:** Python predicate omitted `p_entropy_increase_A2` and `VOI_pi_ALL`, though sealed JSON confirms both also exceed `Ab4`; `P3b` (`72.17%`) and `P4` (`63.22%`) stochastic `[q05, q95]` coverage fall below `87%` OOD (`ND-BANK06-TERM-02`). |
| **`G-BANK06-07` (`P2b` Cost Probe & `P3b` Interval Degradation)** | `v1.1` included `P2b` risk/cost correlation `>= 0.70` and conservative `P3b` degradation. | Pre-terminal `v1.3` locked `A1_pi1` risk probe (`r = 0.7583`); `P3b` checked `ece_fc <= 0.10` only. | **`ND-BANK06-V13-01` & `ND-BANK06-TERM-02`:** Secondary OOD scan-token extrapolation (`A2_pi3`) fails (`r = -0.6943`); `P3b` stochastic coverage drops to `72.17%`. |
| **`G-BANK06-08` (Track B `6`-Axis Disaggregation)** | Disaggregated `6`-axis expenditure vector plus net cost `<= 1.05x` `E_PubBayes`. | `score_terminal_gates.py` tested `P1+P3a` scalar composite `mean_norm_cost` ratio `0.4806 <= 1.05`. | **`NOT_IN_SEALED_JSON` (`UNVERIFIED`):** Per-arm Track B means for the 6 resource axes (`provider_tokens`..`synthetic_ms`) are absent because `evaluate_track_b_policy` only stored episode-level `normalized_total_cost(res)`. |

---

## 3. Separate Sibling Engineering Boundary & Permanent Stop Terms

- **Sibling Engineering Track (`ENG-IDX-01`):** Closed independently under [ENG-IDX-01-CLOSEOUT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/eng-idx-01/ENG-IDX-01-CLOSEOUT-MANIFEST.json) (`SHA-256: a28a7f1d7a01f1e19c15b424a31e2de772e81e1bb396b1e63760c0a06eec7b2e`, preserving `ND-IDX-01`, `ND-IDX-02`, `ND-IDX-03`), with zero live integration into Phoenix or Kammi.
- **Permanent Stop Boundary:** All eight terminal partitions (`terminal_run_v1_3/splits/*.jsonl` + `TERMINAL-SPLITS-CUSTODY-MANIFEST.json`) remain permanently retired. Zero rescoring, zero retraining, zero rescue runs, zero threshold amendments, no `v1.4`, no automatic successor experiments, and no live integration are permitted. Library registration only.
