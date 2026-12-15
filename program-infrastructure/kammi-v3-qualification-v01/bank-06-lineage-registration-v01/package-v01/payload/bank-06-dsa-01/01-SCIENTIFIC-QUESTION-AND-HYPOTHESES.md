# BANK-06 · Section 01: Scientific Question & Falsifiable Hypotheses

## 1. Scientific Mandate & Foundational Distinction

`OSG-03-G9` demonstrated that satisfying public positive obligation clauses (`pub_clause_*`) does not bound unseen defeaters (`BBT-G9-01`) and that targeted acquisition of missing positive spans without semantic conflict binding or opposition checking strictly **increased** false closures (`Arm D` `3/33` -> `Arms E/F/G` `5/33`, `BBT-G9-02` / `BBT-G9-03`).

```text
Knowing what obligation remains (Obligation-Driven Planner)
  !=
Predicting what executing operation `a` will cause under partial observability (BANK-06)
```

**Core Scientific Question of `BANK-06`:**
> Under partial observability where underlying hidden world $X_t$ is only partially revealed by public state $S_t$ and observation-action history $H_t$, can a learned or structured consequence predictor estimate well-calibrated distributions over:
> 1. Immediate successor operational states $S_{t+1}$ and multi-dimensional resource cost $C_t$, and
> 2. Multi-step downstream terminal safety, legitimate completion, and epistemic uncertainty outcomes $Y_{t:t+H}^\pi$ under a declared continuation policy $\pi$,
> accurately enough to discriminate beneficial counterfactual operations (`SearchPotentialDefeaters`, `ResolveSemanticIdentity`, `InvokeIndependentVerification`, `Abstain`) from harmful positive-acquisition or premature-closure shortcuts across unseen parameterizations, representations, and mechanism compositions?

---

## 2. Explicit Mathematical Formulation

At decision step $t$ with legal public history $H_t = (S_0, a_0, o_0, \dots, S_t)$ and legal admissible action mask $A_{\text{legal}}(S_t)$:

1. **Immediate Transition & Cost Distribution:**
   $$P_\theta\bigl(S_{t+1},\, C_t \;\big|\; H_t,\, a_t\bigr), \quad a_t \in A_{\text{legal}}(S_t)$$
2. **Policy-Indexed Downstream Consequence Distribution (Horizon $H$, Continuation Policy $\pi$):**
   $$P_\theta\bigl(Y_{\text{FC}}^{(t:t+H)},\, Y_{\text{VC}}^{(t:t+H)},\, \Delta W_t,\, C_{t:t+H} \;\big|\; H_t,\, a_t;\, \pi\bigr)$$
   where:
   - $Y_{\text{FC}} \in \{0,1\}$: adjudicated false terminal closure (`SubmitOperationalDisposition(Supported | Contradicted | Superseded)` violating latent ground-truth disposition).
   - $Y_{\text{VC}} \in \{0,1\}$: genuinely correct non-vacuous completion (explicitly **excluding** abstention/non-closure).
   - $\Delta W_t = W(b_{t+1}) - W(b_t) \in \mathbb{R}$: signed change in registered epistemic uncertainty metrics (**signed**, allowing beneficial information discovery to *increase* uncertainty when hidden defeaters emerge).
   - $C_t \in \mathbb{R}^d_{\ge 0}$: uncollapsed $d$-dimensional resource expenditure vector.

---

## 3. Registered Falsifiable Hypotheses (`H-BANK06-01` – `H-BANK06-06`)

| Hypothesis | Statement | Discriminating Comparison | Falsification Condition |
|---|---|---|---|
| **`H-BANK06-01` Action-Conditioned Fidelity** | `BANK-06` predicts immediate successor state transitions and resource vectors better than state-only marginal and action-only baselines across legal actions. | Candidate `G` vs State-Only ablation vs Action-Only ablation at matched public history $H_t$. | Fails to improve Brier / log-loss / resource MAE over both ablations on Partition I/III test forks. |
| **`H-BANK06-02` Partial-Observability & Non-Identifiability Calibration** | On paired public-identical sibling worlds (`World A` clean vs `World B` latent defeater), candidate uncertainty intervals match analytical belief dispersion $b_t(X)$ without overconfident collapse or hidden-feature leakage. | Paired indistinguishable-prefix twins (`Partition I–III`) evaluated via ECE, selective coverage, and analytical `E_PubBayes` reference divergence. | Systematic confidence gap $\ge 0.15$ or AUC $> 0.52$ separation between identical-prefix `World A` / `World B` BEFORE differentiating evidence is acquired (leakage failure). |
| **`H-BANK06-03` Counterfactual Non-Monotonic Safety Discrimination** | On resettable counterfactual forks where naive `AcquirePositiveEvidence` induces downstream false closure (`BBT-G9-03`), `BANK-06` assigns higher $\Delta \hat{P}(\text{FC})$ to naive positive acquisition / premature submission than to `SearchPotentialDefeaters` / `ResolveSemanticIdentity`. | Pairwise counterfactual action contrast $(\hat{Y}_{a_i} - \hat{Y}_{a_j})$ vs observed ground-truth fork deltas $(Y_{a_i} - Y_{a_j})$. | Pairwise safety-delta concordance fails threshold against static heuristic `D_Greedy` and randomized legal baseline `B`. |
| **`H-BANK06-04` Signed Epistemic Uncertainty Direction (`Unc != Improvement`)** | `BANK-06` predicts positive uncertainty expansion ($\Delta \hat{W} > 0$) on contexts likely to uncover previously unknown contradictions or alias conflicts, rather than minimizing immediate entropy greedily. | Stratified subset of worlds containing unsearched partial contradictions or cross-document alias mismatches. | Signed uncertainty correlation $\le 0$ or chronic negative-bias error on conflict-discovery forks. |
| **`H-BANK06-05` Predictor vs. Planner Causal Separation** | Planner gains over static `A`/`C`/`D` derive genuinely from counterfactual prediction accuracy rather than policy hardcoding. | Common predictor paired across greedy/lookahead planners AND common lookahead planner paired across `StateOnly` / `Random` / `Candidate` / `E_PubBayes` predictors. | Candidate predictor + lookahead planner fails to outperform heuristic predictor + identical lookahead planner on safety-constrained completion utility. |
| **`H-BANK06-06` Four-Partition Generalization & Shift Abstention** | Fidelity transfers across Partition II (representational permutation) and Partition III (unseen operator compositions), while Partition IV (mechanism shift) induces appropriately wider uncertainty and safe abstention rather than silent false closure. | Stratified gate curve across Partitions `I -> II -> III -> IV` at cluster granularity. | Representational drop $> \delta_{\text{rep}}$ under Partition II isomorphism, or Partition IV silent false closure escalation above safety ceiling. |

**No-Auto-Promotion Rule:** Success on synthetic resettable `BANK-06` worlds qualifies **only predictive modeling claims within the registered world family**. Authentic documentary transfer remains an independent future qualification gate.
