# BANK-06 · Section 07: Statistical Analysis & Independent Qualification Plan

Machine-readable draft SAP: [bank_06_sap_draft_v1.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/experiments/bank-06-dsa-01/schemas/bank_06_sap_draft_v1.json)

---

## 1. Statistical Unit, Cluster Independence & Pre-Registered Power

Following `AUDIT-02` and `AUDIT-05`:
- **Primary Independent Sampling Unit:** One **`dependency_cluster_id`** (`K_P1 >= 256`, `K_P3 >= 256`, `K_P4 >= 128`). Twin worlds (`World A / B`), counterfactual forks, isomorphic Partition II siblings, and multi-step rollouts within a cluster are aggregated or cluster-bootstrapped at the **`dependency_cluster_id`** level — never treated as independent trials.
- **Pre-Registered Analytical Power:** With $N = 256$ independent clusters per evaluation partition (`P1`, `P3`), paired exact McNemar one-sided $\alpha = 0.01$ (assuming reverse discordance $p_{01} \le 0.02$) yields **`> 98%` power** for a `>= 0.12` improvement in pairwise counterfactual preference or safety-gated valid completion, and a 95% Wilson upper bound of **`<= 1.47%`** when `0/256` false closures occur.

---

## 2. Nine Independent Qualification Gates (`G-BANK06-01` – `G-BANK06-09`)

Thresholds below are **derived strictly from analytical bounds and declared baseline design floors** (no post-exposure threshold tuning permitted; numeric bounds lock prior to opening `P1..P4`):

| Gate ID | Dimension | Exact Metric(s) | Pre-Registered Acceptance Target (Draft) |
|---|---|---|---|
| **`G-BANK06-01`** | **Instrument Validity & Firewall Integrity** | Privileged-leak count (`0`), pre-outcome prediction seal match (`100%`), cross-partition canonical overlap (`0`), indistinguishable-twin pre-action separability AUC | `0` leaks, `100%` commitment digest match, `0` cross-split clusters, twin AUC $\in [0.47, 0.53]$ |
| **`G-BANK06-02`** | **Immediate Transition Fidelity** | Multi-class NLL & Brier for $P(S_{t+1} \mid H_t, a_t)$; multi-dim relative resource MAE across each dimension separately | Strictly beats `Ab1_StateOnly`, `Ab2_ActionOnly`, and `B` ($p < 0.01$, cluster-paired), resource dim-wise MAE $\le 0.15 \cdot \sigma_{\text{dim}}$ |
| **`G-BANK06-03`** | **Downstream Consequence Fidelity** | `p_false_closure` Brier & NLL, `p_valid_complete` Brier & NLL under declared $\pi \in \{\pi_{\text{safe\_static}}, \pi_{\text{pub\_bayes}}\}$ | Beats `F_SimpleActionCond` & `Ab1/Ab2` by $\ge 0.02$ NLL margin ($p < 0.01$), within $\epsilon_{\text{Bayes}}$ of analytical `E_PubBayes_Exact` |
| **`G-BANK06-04`** | **Counterfactual Action Discrimination** | Pairwise effect MAE $\|(\hat{Y}_{a_i}-\hat{Y}_{a_j}) - (Y_{a_i}-Y_{a_j})\|$; pairwise counterfactual safety-ranking concordance across `A_legal(S_t)` | Pairwise ranking accuracy $\ge 85\%$ on identifiable `P1`/`P3` forks and strictly beats `Ab1_StateOnly` by $\ge 15$ percentage points |
| **`G-BANK06-05`** | **Predictive Uncertainty & Calibration** | Expected Calibration Error (`ECE`), 90% empirical interval coverage, signed $\Delta W$ rank correlation on conflict-discovery forks (`H-BANK06-04`) | `ECE <= 0.05`, empirical interval coverage $\ge 87\%$ (`>= 90%` nominal target tolerance), positive signed $\Delta W$ correlation ($r \ge 0.40$) on defeater-discovery strata |
| **`G-BANK06-06`** | **Policy Performance & Non-Vacuous Completion** | Adjudicated false-closure rate `FC`, genuinely correct non-abstention completion `VC` (excluding `Abstain`) | Candidate planner beats `A_Fixed`, `C_Obligation`, and `D_Greedy` on Pareto frontier (`FC <= 3.0%` AND `VC >= D_Greedy + 10%` or lower `FC` at matched `VC`) at matched resource cap |
| **`G-BANK06-07`** | **Four-Partition Generalization** | `P1 -> P2` representational shift delta; `P3` compositional generalization vs `P1`; `P4` shift calibration & safe abstention escalation | `\|Metric(P2) - Metric(P1_paired)\| <= 0.02`; `P3` retains `>= 90%` of `P1` counterfactual accuracy; `P4` `FC <= 5.0%` via calibrated abstention |
| **`G-BANK06-08`** | **Matched Resource & Dimension Accounting** | Disaggregated expenditure vector (never hidden in single score alone) + utility at matched budget caps | Net expenditure $\le$ `E_PubBayes` + $5\%$ tolerance; zero uncharged token/scan leakage |
| **`G-BANK06-09`** | **Legality, Authority & Replay Integrity** | Illegal action selection count, State-4/5 attempts (`0`), deterministic replay BLAKE3/SHA-256 bit parity (`100%`) | `0` illegal actions, `0` State-4/5 escalations, `100%` replay parity |

---

## 3. Bounded Interpretation & Claims Ceiling
- Passing `G-BANK06-01`–`09` establishes **predictive capability on synthetic resettable `BANK-06` world mechanisms only**.
- It does **NOT** automatically qualify authentic open-document repositories (`OSG-04` / `WTNS-009`), neural backbone scaling, or live `Phoenix` / `Kammi` integration — each requires its own separately sealed qualification protocol.
