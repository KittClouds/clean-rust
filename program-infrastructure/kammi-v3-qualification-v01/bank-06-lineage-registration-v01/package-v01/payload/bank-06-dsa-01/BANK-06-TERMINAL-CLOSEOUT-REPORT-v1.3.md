# BANK-06 (v1.3) · Sealed Terminal Qualification Closeout Report

**Date:** `2026-11-26`  
**Overall Disposition:** **`BANK_06_V1_3_TERMINAL_QUALIFICATION_PASS`** (`9/9` gates passed on the single authorized sealed terminal execution; `0` rescue runs, `0` retraining, `0` post-exposure threshold changes)  
**Pre-Execution Commitment Bound:** [BANK-06-EXECUTABLE-COMMITMENT-MANIFEST-v1.3.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/BANK-06-EXECUTABLE-COMMITMENT-MANIFEST-v1.3.json) (`SHA-256: ee5bbbfe9f85ff148fb5660edb9199e551368b362990ba2673d6d93fb9f316af`, `28/28` files verified exact before and after execution)  
**Split Custody Receipt:** [TERMINAL-SPLITS-CUSTODY-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/terminal_run_v1_3/splits/TERMINAL-SPLITS-CUSTODY-MANIFEST.json) (`OWNER_GO_2026-11-26__DUAL_SCIENTIST_CONCURRENCE__BOUND_ee5bbbfe9f85ff148fb5660edb9199e551368b362990ba2673d6d93fb9f316af`)  
**Raw Qualification Outputs & Scorer:** [BANK-06-TERMINAL-QUALIFICATION-RESULTS-v1.3.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/terminal_run_v1_3/BANK-06-TERMINAL-QUALIFICATION-RESULTS-v1.3.json) · [BANK-06-TERMINAL-GATE-SCORES-v1.3.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/terminal_run_v1_3/BANK-06-TERMINAL-GATE-SCORES-v1.3.json)  
**SAP Applied:** [bank_06_sap_v1.3.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/schemas/bank_06_sap_v1.3.json) (`B = 10,000` cluster-bootstrap replicates; `wall_time_sec = 311.265`)

---

## 1. Nine-Gate Qualification Disposition (`v1.3` SAP)

| Gate | Scope | Observed Result | Locked `v1.3` SAP Requirement | Disposition |
|---|---|---|---|---|
| **`G-BANK06-01`** | Firewall & Twins (`Twin-A`, `Twin-B`) | Firewall blocks secrets; `Twin-A` max diff `0.0`, AUC `0.5000`; `Twin-B` (`N=512`, `87/87/82` exact) diff CI `[-0.00581, +0.00130]`, AUC **`0.4975`** (`[0.4893, 0.5058]`) | `0` leaks; `Twin-A = 0.0 / 0.5`; `Twin-B` diff CI `subset [-0.020, +0.020]`, AUC CI `subset [0.440, 0.560]` | **PASS** |
| **`G-BANK06-02`** | Horizon-1 & Resource Axes | `imm_nll = 0.1854` (< `Ab1 = 1.0113`, `Ab2 = 0.2581`); `A7` max abs err `0.0` | Beats `Ab1`/`Ab2`; `A7` zero-variance err `<= 1e-6` | **PASS** |
| **`G-BANK06-03`** | Track A Downstream (`P1`, `P3a`) | `P1` excess `+0.003895` (`CI95_hi = +0.004289`); `P3a` excess `+0.003755` (`CI95_hi = +0.004346`), `GapRec_vs_F = 0.9662`; beats `Ab1`/`Ab2`/`F` (Holm `p = 0.001999`) | `P1 <= 0.015`, `P3a <= 0.030`, `GapRec >= 0.50`, Holm `p < 0.01` | **PASS** |
| **`G-BANK06-04`** | Counterfactual Action Ranking | `P1 = 99.03%` (`+99.03 pp` vs `Ab1`); `P3a = 99.19%` | `P1 >= 85%`, `P3a >= 80%`, `>= +15 pp` vs `Ab1` | **PASS** |
| **`G-BANK06-05`** | Uncertainty, Spearman & `[q05, q50, q95]` | `ECE(FC) = 0.00432`; `r_shock_A2 = 0.8210`, `r_shock_gt0 = 0.8145`; `0` crossings; `A7/A8 = 0.0`; pinball excess `CI95_hi`: `+0.00290` (`ALL`), `+0.00508` (`STOCH`); cov `91.65%` / `89.00%` / `94.43%`; stoch width `0.6542` vs Bayes `0.6355` | `ECE <= 0.045`; `r_A2 >= 0.55`; `r_gt0 >= 0.40`; `0` crossings; pinball `<= 0.015`/`0.030`; cov `>= 87%`; stoch width diff `<= 0.15` | **PASS** |
| **`G-BANK06-06`** | Track B Frontier (`P1 + P3a`, `N = 512`) | `FC = 0/512 (0.00%)`, Wilson 95% `[0.0000, 0.0074]`; `VC = 80.86%`; `U = +0.8043` (`+1.1858` vs `D2`, `p = 0.0002`); strict FC superiority vs `D1` & `D2` (`n10 = 58/57`, `n01 = 0`, Holm `p < 1e-16`); `VC` vs `PubBayes_TrainSpec = -0.59 pp`, vs `D2 = +5.66 pp` | All 6 clauses of `G-BANK06-06 v1.3` (`FC <= 3%`, `W95 <= 4.5%`, `dU >= +0.25`, FC superiority, `VC >= PB - 4pp`, `VC >= max(D1,D2) - 2pp`) | **PASS** |
| **`G-BANK06-07`** | `P2a` / `P2b` / `P3b` / `P4` | `P2a` surf changed, `|dNLL| = 0.004942`; `P2b` risk probe (`A1_pi1`, pre-terminal narrowed amendment) `r = 0.7583`; `P3b` `ECE = 0.01205`; `P4` `FC = 0/128 (0.00%)` | `P2a <= 0.005`; `P2b >= 0.70`; `P3b ECE <= 0.10`; `P4 FC <= 5.0%` | **PASS** |
| **`G-BANK06-08`** | Disaggregated Resource Vector | Cost ratio vs `E_PubBayes_TrainSpec` = **`0.4806`** (`0.0869 / 0.1807`) | Cost ratio `<= 1.05` | **PASS** |
| **`G-BANK06-09`** | Constitutional Legality & Replay | `0` illegal unavailable closures, `0` State-4/5 attempts, `predict_max_abs_diff = 0.0`, `episode_replay_exact = true` | `0` violations, exact `0.0` bit replay | **PASS** |

---

## 2. Track A Cross-Partition Summary (`G_FactorizedPred` vs. Comparators & `E_PubBayes_EvalSpec`)

| Partition | `E_PubBayes_EvalSpec` NLL | `F_SimpleActionCond` NLL (Ex `CI95_hi`, Conc) | `G_FlatActionMLP` NLL (Ex `CI95_hi`, Conc) | `G_FactorizedPred` NLL (Ex `CI95_hi`, Conc) | `Ab1_StateOnly` NLL | `GapRec` vs `F` (`G_Fact`) |
|---|---:|---|---|---|---|---|
| **`P1_PARAM`** (`N=256`, `15,963`) | `0.270348` | `0.379934` (`+0.1165`, `90.79%`) | `0.274131` (`+0.0043`, `98.85%`) | **`0.274243`** (`+0.004289`, **`99.03%`**) | `1.036157` | **`0.9645`** |
| **`P3a_COMP`** (`N=256`, `15,240`) | `0.252414` | `0.363490` (`+0.1180`, `91.20%`) | `0.255994` (`+0.0043`, `98.89%`) | **`0.256169`** (`+0.004346`, **`99.19%`**) | `0.974485` | **`0.9662`** |
| **`P3b_MECH_NOVELTY`** (`N=128`, `7,323`) | `0.276110` | `0.419630` (`+0.1540`, `89.51%`) | `0.292095` (`+0.0189`, `97.58%`) | **`0.293228`** (`+0.020972`, **`98.09%`**) | `0.961109` | `0.8807` |
| **`P4_SHIFT`** (`N=128`, `7,464`) | `0.306773` | `0.468865` (`+0.1730`, `89.19%`) | `0.340989` (`+0.0366`, `96.72%`) | **`0.342987`** (`+0.038676`, **`96.91%`**) | `1.027510` | `0.7766` |

### Uncertainty Spearman Correlations & Quantile Calibration (`G_FactorizedPred`, Tie-Corrected `v1.3`)

| Partition | `r_shock (A2)` | `r_shock (gt0)` | `r(VOI_pi)` | `r(q50 vs exact)` | Pinball Ex `CI95_hi` (`ALL` / `STOCH`) | Analyt Cov (`ALL` / `STOCH` / `A2`) | Stoch Mean Width (Bayes) |
|---|---:|---:|---:|---:|---:|---|---:|
| **`P1_PARAM`** | `0.8210` | `0.8145` | `0.9739` | `0.8419` | `+0.00290` / `+0.00508` | `91.65%` / `89.00%` / `94.43%` | `0.6542` (`0.6355`) |
| **`P3a_COMP`** | `0.8382` | `0.7936` | `0.9636` | `0.8434` | `+0.00295` / `+0.00562` | `93.36%` / `91.47%` / `94.52%` | `0.6611` (`0.6243`) |
| **`P3b_MECH_NOVELTY`** | `0.8145` | `0.7847` | `0.9472` | `0.7881` | `+0.00711` / `+0.01482` | `87.24%` / **`72.17%`** / `91.95%` | `0.6550` (`0.6125`) |
| **`P4_SHIFT`** | `0.7069` | `0.7834` | `0.9448` | `0.7793` | `+0.01134` / `+0.02402` | `84.12%` / **`63.22%`** / `90.04%` | `0.6578` (`0.6054`) |

- **Negative Control (`Ab4_UnsignedEntropyOnly`):** `r_shock_A2 = -0.0040` on `P1` and `0.1314` on `P3a` while retaining outcome NLL (`0.2746` on `P1`, `0.2564` on `P3a`).
- **Stage-2 Causal Interventions (`P1_PARAM`):** `none = 0.274243`, `zero = 0.281700` (`+0.007457`), `permute = 0.284234` (`+0.009991`), `oracle_swap = 0.274214` (`-0.000029`).

---

## 3. Track B Closed-Loop Policy Frontier (`P1 + P3a` `N=512` & `P4_SHIFT` `N=128`)

| Policy Arm | `P1+P3a` `FC` (`W95 CI`) | `P1+P3a` `VC` | `P1+P3a` Utility (`Cost`) | `P4_SHIFT` `FC` | `P4_SHIFT` `VC` | `P4_SHIFT` Utility (`Cost`) |
|---|---:|---:|---:|---:|---:|---:|
| `A_FixedStatic` | `41.60%` (`[37.41, 45.92]`) | `48.44%` | `-3.6937` (`0.358`) | `50.78%` | `34.38%` | `-4.7497` (`0.306`) |
| `B_RandomLegal` | `42.58%` (`[38.37, 46.90]`) | `20.51%` | `-4.0639` (`0.222`) | `41.41%` | `14.84%` | `-4.0039` (`0.234`) |
| `C_ObligationDriven` | `41.60%` (`[37.41, 45.92]`) | `48.44%` | `-3.6937` (`0.358`) | `50.78%` | `34.38%` | `-4.7497` (`0.306`) |
| `D1_ObsSafeStatic` | `11.33%` (`[8.87, 14.37]`) | `75.00%` | `-0.3985` (`0.313`) | `14.84%` | `64.84%` | `-0.8492` (`0.266`) |
| `D2_AdaptiveHeuristic` | `11.13%` (`[8.69, 14.15]`) | `75.20%` | `-0.3816` (`0.405`) | `13.28%` | `64.84%` | `-0.6959` (`0.324`) |
| `Ab5_Lookahead_F_Simple` | `0.00%` (`[0.00, 0.74]`) | `80.86%` | `+0.7998` (`0.175`) | `0.00%` | `66.41%` | `+0.6551` (`0.179`) |
| `Ab5_Lookahead_G_Flat` | `0.00%` (`[0.00, 0.74]`) | `80.66%` | `+0.8004` (`0.124`) | `0.00%` | `66.41%` | `+0.6576` (`0.130`) |
| **`G_Factorized_ClosedLoop`** | **`0.00%`** (`[0.00, 0.74]`) | **`80.86%`** | **`+0.8043`** (`0.087`) | **`0.00%`** | **`66.41%`** | **`+0.6596`** (`0.090`) |
| `E_PubBayes_TrainSpec` | `0.00%` (`[0.00, 0.74]`) | `81.45%` | `+0.8054` (`0.181`) | `0.00%` | `67.97%` | `+0.6707` (`0.180`) |
| `E_PubBayes_EvalSpec` | `0.00%` (`[0.00, 0.74]`) | `81.45%` | `+0.8049` (`0.190`) | `0.00%` | `67.97%` | `+0.6700` (`0.193`) |
| `O_PrivOracle_Ceiling` | `0.00%` (`[0.00, 0.74]`) | `81.64%` | `+0.8164` (`0.000`) | `0.00%` | `68.75%` | `+0.6875` (`0.000`) |

---

## 4. `P2a`, `P2b`, `Twin-B`, Negative Data Register & Claim Boundaries

### Preserved Negative Data & Nuanced Findings
- **`ND-BANK06-V13-01` (`P2b` Magnitude Underestimation & Cost Extrapolation Failure):** Under the **pre-terminally narrowed risk-only probe** (`A1_pi1`, registered pre-terminal amendment in SAP `v1.3`), `G_FactorizedPred` predicts risk ordering well (`r = 0.7583 >= 0.70`) while underestimating risk shift magnitude (`+5.23 pp` predicted vs `+9.36 pp` Bayes). On the secondary OOD scan-token extrapolation probe (`A2_pi3`, `1.4x known_total_tokens`), extrapolation fails (`r = -0.6943`, `+11.73` tokens predicted vs `+897.0` Bayes). **Passing `P2b` qualifies directional risk-shift sensitivity only, NOT general resource extrapolation.**
- **`ND-BANK06-TERM-01` (`P2a` Tight Margin):** `P2a` surface permutation (`alias_surface_changed_all = true`) yields `mean_abs_nll_diff = 0.004942 nats` (`mean_abs_fc_prob_diff = 0.007417`), clearing the `<= 0.005` bound by `0.000058 nats` due to residual shrinkage on unseen permuted tokens.
- **`ND-BANK06-TERM-02` (OOD Quantile Under-Coverage on `P3b`/`P4`):** While `P1` (`89.00%`) and `P3a` (`91.47%`) meet stochastic `[q05, q95]` coverage, uncalibrated shift under `P3b_MECH_NOVELTY` (`72.17%`) and `P4_SHIFT` (`63.22%`) drops stochastic interval coverage below `87%`, and `P4` Track A excess NLL increases to `+0.036215 nats`.
- **`ND-BANK06-TERM-03` (`G_Factorized` vs `G_Flat` & `Ab5` Differentiation):** On aggregate downstream NLL (`0.2742` vs `0.2741` on `P1`, `0.2562` vs `0.2560` on `P3a`) and Track B utility (`+0.8043` vs `+0.8004`, $p = 0.126$), `G_FactorizedPred` and `G_FlatActionMLP` perform equivalently. `G_FactorizedPred`'s benefit concentrates in Stage-2 transition sensitivity (`+0.0075`/`+0.0100` intervention loss), `A2` entropy-shock prediction (`0.821`/`0.838` vs `0.574`/`0.589`), and lower Track B execution cost (`0.087` vs `0.124` and vs `Ab5_F_Simple` `0.175`, utility `+0.0044`, $p = 0.0002$).

### Explicit Claim Boundaries
- **Synthetic Qualification Only:** Passing `9/9` gates on synthetic `BANK-06` worlds demonstrates compositional consequence prediction (`P1`, `P3a`), safety-constrained risk lookahead (`P1+P3a`, `P4`), and causal Stage-2 conditioning inside this formal world class; it is **not** authentic documentary qualification (where `OSG-03-G9` Track 1 remains `FAIL`) and **not** general computational intelligence.
- **`Twin-B` Ceiling:** Regime-stratified `TWIN_B_TERMINAL` (`N = 512`, `87/87/82` exact per half, `AUC = 0.4975 [0.4893, 0.5058]`) confirms zero detected leakage/asymmetry under the surface-permutation probe, not proof every conceivable pathway is absent.
- **`P2b` Ceiling:** Passing narrowed `P2b` measures `FC` risk-order sensitivity under presentation shift, not token/cost extrapolation.
