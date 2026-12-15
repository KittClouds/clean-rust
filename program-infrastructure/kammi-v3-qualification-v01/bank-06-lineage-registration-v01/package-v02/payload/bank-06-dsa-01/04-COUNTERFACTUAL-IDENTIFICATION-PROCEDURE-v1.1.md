# BANK-06 · Section 04 (v1.1): Expected vs. Realized Counterfactual Identification & Dual-Class Twin Protocol

**Key v1.1 Amendments:** `AMD-02` (Twin-A parity vs Twin-B balanced equivalence), `AMD-04` (analytical Bayes uncertainty), `AMD-05` (6 separated expected vs realized counterfactual estimands + tie margin $\eta_{\text{rank}}$), `AMD-06` ($\Delta H_{\text{real}}$, $\text{EIG}$, $\text{VOI}$), `AMD-07` (Track A fixed $\pi$ vs Track B closed-loop).

---

## 1. Six Separated Counterfactual Estimands (`AMD-05`)

Under partial observability ($X_t \mid H_t$ uncertain) and stochastic verification/search noise $\omega$, a single realized fork draw $Y^{(k)}$ contains irreducible randomness. `BANK-06` distinguishes:

| # | Estimand | Exact Mathematical Definition | Scoring & Calibration Rule |
|---|---|---|---|
| **1** | **Conditional Expected Action Consequence** | $\mu_Y(H_t, a; \pi, H) = \mathbb{E}_{X_t \mid H_t,\, \omega}\!\left[\mathbf{e}_{\text{outcome}}(Y_{t:t+H}^\pi(X_t, a, \omega))\right] \in \Delta^5$ | Evaluated against analytical belief-filter expectations (`E_PubBayes`) OR $M_{\text{MC}} = 64$ independent conditional latent/RNG rollouts (**Track A**). |
| **2** | **Realized Fork Outcome** | Single-draw 6-class one-hot outcome $Y^{(k)}(H_t, a, X_t, \omega)$ | Proper scoring rules (multi-class **NLL**, multi-class **Brier**, **ECE**) evaluated on the **FULL registered sample** including irreducible uncertain twins (never filtered to deterministic subset!). |
| **3** | **Expected Action-Effect Contrast** | $\Delta \mu_{a_i, a_j}(H_t; \pi, H) = \mu_Y(H_t, a_i; \pi, H) - \mu_Y(H_t, a_j; \pi, H)$ | Pairwise contrast MAE against analytical expected difference; defines **identifiable action rankings** vs **practical ties**. |
| **4** | **Realized Paired Contrast** | $\Delta Y^{(k)}_{a_i, a_j} = Y^{(k)}(a_i) - Y^{(k)}(a_j)$ (executed via common random numbers or resettable twin snapshot) | Auxiliary diagnostic checking realized variance vs predicted dispersion. |
| **5** | **Expected Policy Regret** | $\mathcal{R}_{\text{exp}}(H_t; \pi_{\text{cand}}) = \max_{a \in A_{\text{legal}}} V^*(H_t, a) - V^{\pi_{\text{cand}}}(H_t)$ | Compares closed-loop planners strictly on **expected** value (no penalty for lucky/unlucky coin flips). |
| **6** | **Realized Episode Performance** | Observed `FC`, `VC`, `Abstain`, `VerifUnavail`, `BudgetExhaust`, `CostVector` across full test episodes (**Track B**) | Primary clinical/operational closeout vector reported alongside exact Wilson CIs & cluster-paired comparisons. |

---

## 2. Identifiable Rankings vs. Practical Ties (`AMD-05`)

Before evaluation opens, register the pairwise expected-utility/risk discrimination margin:
- **Identifiable Action Pair $(a_i, a_j)$:** $|\Delta \mu_{\text{FC}}(a_i, a_j)| > \eta_{\text{rank}} = 0.030$ **OR** (at $|\Delta \mu_{\text{FC}}| \le 0.030$) $|\Delta \mu_{\text{VC}}(a_i, a_j)| > \eta_{\text{rank}} = 0.030$ **OR** $|\Delta \mathbb{E}[U](a_i, a_j)| > 0.050$.
- **Practical Tie / Near-Tie:** All remaining pairs. Ranked concordance (`G-BANK06-04`) scores **strictly on identifiable pairs** so calibrated predictors are never punished for arbitrary tie breaking under symmetric uncertainty, while expected-probability NLL / Brier score EVERY sample cleanly!

---

## 3. Track A Frozen Continuations vs. Track B Closed-Loop (`AMD-07`)

- **Track A (Predictive Fidelity — Shared Policy Only):** Every predictor (`Ab1`, `Ab2`, `Ab3`, `F`, `G_Flat`, `G_Factorized`, `E_PubBayes`) must predict Horizon-1 transitions AND Horizon-$H \in \{1, 3, 6\}$ downstream 6-class consequences under the **exact same three frozen continuation policies**:
  1. $\pi_1 = \text{GreedyObligationStatic}$ (selects `A1` -> `Submit(Supported)` unless hard-blocked)
  2. $\pi_2 = \text{ConservativeTwoStepHeuristic}$ (prioritizes `A2` + `A3` if budget permits, else `A7`)
  3. $\pi_3 = \text{AnalyticalPubBayesThreshold}$ (frozen Bayes-derived reference policy computed from fixed DEV table)
- **Track B (Closed-Loop Planning):** Only in Track B does the planner's choice of trajectory depend on the candidate's own predictions (`M + planner(M)`), audited via counterfactual swap `Ab5` (`predictor x planner`).

---

## 4. Dual-Class Indistinguishable Twin Audit (`AMD-02`)

1. **Class A (`Twin-A`, Byte-Identical Public Inputs, $N \ge 256$ pairs):** `twin_0` (clean) and `twin_1` (latent defeater) serialize to byte-identical `canonical_input_digest`. **Requirement:** Deterministic candidate prediction difference $= \mathbf{0.0}$ (`100%` bit-exact parity); balanced Mann-Whitney AUC with average-rank tie handling $= \mathbf{0.5000}$ identically!
2. **Class B (`Twin-B`, Surface-Distinct, Probabilistically Indistinguishable, $N = 512$ cluster pairs):** Surface strings / neutral headers / ordering differ across `twin_0` vs `twin_1` (`P2a`-invariant transform) while conditional distribution $P(X_t \mid H_t)$ is analytically identical (`0.50` / `0.50` or matched asymmetric prior). **Requirement (`ANALYTICAL_CALCULATION` verified power):**
   - Paired prediction difference $\Delta \hat{p}_i = \hat{p}(\text{twin}_{1,i}) - \hat{p}(\text{twin}_{0,i})$: 90% cluster-bootstrap **TOST** confidence interval strictly inside **`[-0.020, +0.020]`** (`> 99.9%` analytical power for $\sigma_\Delta \le 0.06$);
   - Balanced paired **AUC** (tie-adjusted average ranks) 90% cluster-bootstrap confidence interval strictly inside **`[0.440, 0.560]`** (`90.69%` analytical power at $n_1 = n_2 = 512$, `SE = 0.0181`).
