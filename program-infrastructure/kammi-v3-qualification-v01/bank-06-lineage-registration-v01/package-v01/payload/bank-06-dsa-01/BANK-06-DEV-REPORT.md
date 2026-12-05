# BANK-06 · Authorized `TRAIN`/`DEV` Development Results & Readiness Report

**Status:** `DEV_DEVELOPMENT_COMPLETE__TERMINAL_UNOPENED` (`terminal_splits_generated = False`)
**Selected Architecture Hyperparameters (from `TRAIN` CV):** `hidden_dim=128`, `depth=2`, `lr=0.001`

## 1. Track A — Fixed-Continuation Fidelity on `DEV` (`N = 256` clusters)

| Model | Params | Expected NLL | Excess vs `E_PubBayes` (95% Upper CI) | GapRec vs `Ab1` | Identifiable Concordance | `PosShock` Corr | `VOI` Corr |
|---|---:|---:|---:|---:|---:|---:|---:|
| **`E_PubBayes_Floor`** | Analytical | `0.2493` | `0.0000` | `1.000` | `1.000` | — | — |
| `Ab1_StateOnly` | `18,333` | `1.0072` | `0.7579` (`0.7731`) | `—` | `0.000` | `0.086` | `0.379` |
| `Ab2_ActionOnly` | `18,333` | `0.5442` | `0.2949` (`0.3190`) | `—` | `0.917` | `0.162` | `0.861` |
| `Ab3_Markov_S_Only` | `53,021` | `0.2540` | `0.0047` (`0.0057`) | `—` | `0.987` | `0.164` | `0.969` |
| `Ab4_UnsignedEntropyOnly` | `53,021` | `0.2514` | `0.0021` (`0.0024`) | `—` | `0.990` | `-0.032` | `0.974` |
| `F_SimpleActionCond` | `4,901` | `0.3530` | `0.1037` (`0.1104`) | `0.863` | `0.914` | `0.200` | `0.864` |
| `G_FlatActionMLP` | `34,845` | `0.2513` | `0.0021` (`0.0023`) | `0.997` | `0.987` | `0.018` | `0.969` |
| `G_FactorizedPred` | `53,021` | `0.2510` | `0.0017` (`0.0020`) | `0.998` | `0.991` | `0.196` | `0.973` |

## 2. Stage-2 Intermediate Transition Causal Intervention Diagnostic (`G_FactorizedPred`)

- `none`: NLL = `0.2510`
- `zero`: NLL = `0.2580` (delta `+0.0070`)
- `permute`: NLL = `0.2623` (delta `+0.0113`)
- `oracle_swap`: NLL = `0.2510` (delta `-0.0000`)

## 3. Track B — Closed-Loop Operational Frontier on `DEV` (`N = 256` clusters)

| Policy Arm | `FC` Rate (Wilson 95% CI) | `VC` Rate | Abstain | Mean Utility | Norm Cost |
|---|---:|---:|---:|---:|---:|
| `A_FixedStatic` | `0.348` (`[0.292, 0.408]`) | `0.562` | `0.090` | `-2.933` | `0.385` |
| `B_RandomLegal` | `0.461` (`[0.401, 0.522]`) | `0.191` | `0.348` | `-4.430` | `0.247` |
| `C_ObligationDriven` | `0.348` (`[0.292, 0.408]`) | `0.562` | `0.090` | `-2.933` | `0.385` |
| `D1_ObsSafeStatic` | `0.074` (`[0.048, 0.113]`) | `0.816` | `0.109` | `0.058` | `0.324` |
| `D2_AdaptiveHeuristic` | `0.066` (`[0.042, 0.104]`) | `0.824` | `0.109` | `0.139` | `0.419` |
| `E_PubBayes_TrainSpec` | `0.000` (`[0.000, 0.015]`) | `0.852` | `0.148` | `0.843` | `0.181` |
| `Ab5_Lookahead_F_Simple` | `0.000` (`[0.000, 0.015]`) | `0.816` | `0.184` | `0.806` | `0.213` |
| `Ab5_Lookahead_G_Flat` | `0.000` (`[0.000, 0.015]`) | `0.836` | `0.164` | `0.829` | `0.131` |
| `G_Factorized_ClosedLoop` | `0.000` (`[0.000, 0.015]`) | `0.828` | `0.172` | `0.819` | `0.181` |
| `O_PrivOracle_Ceiling` | `0.000` (`[0.000, 0.015]`) | `0.855` | `0.145` | `0.855` | `0.000` |

## 4. `DEV` Twin Checks & Stop Boundary
- **`DEV_TWIN_A`:** `max_abs_diff = 0.0`, `balanced_auc = 0.5000`
- **`DEV_TWIN_B`:** paired diff 90% cluster CI `[-0.00640, +0.00089]`, balanced AUC 90% CI = `0.4767` (`[0.4682, 0.4849]`)
- **Terminal Evaluation Partitions (`P1..P4`):** `0` generated, `0` opened.
